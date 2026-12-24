// Sources/CheZoteroMCPCore/DuplicateMerge.swift
//
// Merges duplicates into one item through the Zotero Web API.
// The server deletes every attachment and note below an item that it deletes, at once and not by way of the trash.
// So the duplicates are deleted last, in one request, and only when everything a merge keeps is on the kept item.

import Foundation

/// One merge. It writes in this order: the kept item, each child item, the deletion. It stops at the first step that
/// fails or whose result is unknown, and the same merge can be run again: it starts from what the server has then.
struct DuplicateMerge {
    let api: ZoteroWebAPI
    let target: LibraryTarget
    let keepKey: String
    let duplicateKeys: [String]

    /// The Web API takes at most this many keys in one request.
    static let maximumDuplicates = 50

    /// - Parameter deleteKeys: A key that is listed twice counts once.
    init(api: ZoteroWebAPI, target: LibraryTarget, keepKey: String, deleteKeys: [String]) {
        self.api = api
        self.target = target
        self.keepKey = keepKey
        var seen = Set<String>()
        duplicateKeys = deleteKeys.filter { seen.insert($0).inserted }
    }

    /// Returns the report of a merge that was completed. Throws `Stopped` when it wrote something and then stopped, and
    /// any other error when it wrote nothing.
    func run() async throws -> String {
        guard !duplicateKeys.contains(keepKey) else {
            throw refusal("keep_key \(keepKey) is also in delete_keys, so the item to keep would be deleted")
        }
        guard duplicateKeys.count <= Self.maximumDuplicates else {
            throw refusal("one merge can delete at most \(Self.maximumDuplicates) duplicates, and delete_keys has \(duplicateKeys.count)")
        }

        // Read everything from the server before the first write: the local database may not have the latest tags,
        // collections, fields and child items, and what is missing here would be overwritten or deleted.
        let kept = try await keptItem()
        var duplicates: [ZoteroServerItem] = []
        for key in duplicateKeys { duplicates.append(try await mergeableItem(key)) }
        guard try await api.canReadNotes(target: target) else {
            throw refusal("the API key has no access to notes, so notes of a duplicate would be deleted unseen; allow it at https://www.zotero.org/settings/keys")
        }
        var children: [ZoteroServerItem] = []
        for key in duplicateKeys { children += try await api.getChildren(itemKey: key, target: target).items }
        let merge = try DuplicateDetector.computeMerge(primary: kept, secondaries: duplicates)

        // One write for all changes to the kept item, with the version it was read at
        var changes: [String: Any] = merge.fieldsToFill
        if !merge.addedTags.isEmpty { changes["tags"] = try kept.tags() + merge.addedTags }
        if !merge.addedCollections.isEmpty { changes["collections"] = try kept.collections() + merge.addedCollections }

        var progress = Progress(keepKey: keepKey, toMove: children)
        do {
            if !changes.isEmpty {
                progress.step = .writingToKept
                try await api.patchItem(itemKey: keepKey, fields: changes, version: kept.version, target: target)
                progress.writtenToKept = changes.keys.sorted()
            }
            for child in children {
                progress.step = .moving(child.key)
                try await api.patchItem(itemKey: child.key, fields: ["parentItem": keepKey], version: child.version, target: target)
                progress.moved.append(child)
            }
            progress.step = .checking
            let libraryVersion = try await versionWithNothingLeftToLose(duplicates)
            progress.step = .deleting
            try await api.deleteItems(itemKeys: duplicateKeys, libraryVersion: libraryVersion, target: target)
        } catch {
            throw Stopped(progress: progress, cause: error)
        }
        return report(kept: kept, merge: merge, moved: progress.moved)
    }

    // MARK: - Reading

    /// Reads an item for a merge. A merge carries over tags, collections, fields and child items, so an attachment, note
    /// or annotation is refused: its file or text would be lost.
    private func mergeableItem(_ key: String) async throws -> ZoteroServerItem {
        let item = try await api.getItem(itemKey: key, target: target)
        if ["attachment", "note", "annotation"].contains(item.itemType) {
            throw refusal("item \(key) is of type \(item.itemType), which cannot be merged")
        }
        return item
    }

    /// The kept item. In the trash it would disappear, with everything the merge put there, when the trash is emptied.
    private func keptItem() async throws -> ZoteroServerItem {
        let item = try await mergeableItem(keepKey)
        guard !item.isInTrash else { throw ZoteroWebAPIError.writeFailed("the item to keep, \(keepKey), is in the trash") }
        return item
    }

    /// Makes sure that the kept item has everything a merge keeps, and returns the version of the library for the deletion.
    /// It is the version of the first answer here: a change that these reads do not show makes the deletion fail.
    private func versionWithNothingLeftToLose(_ duplicates: [ZoteroServerItem]) async throws -> Int {
        var versions: [Int] = []
        for duplicate in duplicates {
            let below = try await api.getChildren(itemKey: duplicate.key, target: target)
            versions.append(below.libraryVersion)
            guard below.items.isEmpty else {
                throw ZoteroWebAPIError.writeFailed("\(duplicate.key) has child items again: \(below.items.map(\.key).joined(separator: ", "))")
            }
        }
        for duplicate in duplicates {
            guard try await mergeableItem(duplicate.key).hasSameContent(as: duplicate) else {
                throw ZoteroWebAPIError.itemChanged(duplicate.key)
            }
        }
        let left = try DuplicateDetector.computeMerge(primary: try await keptItem(), secondaries: duplicates)
        guard left.addedTags.isEmpty, left.addedCollections.isEmpty, left.fieldsToFill.isEmpty, let version = versions.first else {
            throw ZoteroWebAPIError.itemChanged(keepKey)
        }
        return version
    }

    private func refusal(_ reason: String) -> ZoteroWebAPIError {
        .writeFailed("\(reason). Nothing was changed.")
    }

    // MARK: - Reporting

    private func report(kept: ZoteroServerItem, merge: (addedTags: [[String: Any]], addedCollections: [String], fieldsToFill: [String: String]),
                        moved: [ZoteroServerItem]) -> String {
        var lines = ["## Merge Result", "Keeping: [\(keepKey)] \(kept.title ?? "(untitled)")", ""]
        if !merge.addedTags.isEmpty {
            lines.append("Tags merged: +\(merge.addedTags.compactMap { $0["tag"] as? String }.sorted().joined(separator: ", "))")
        }
        if !merge.addedCollections.isEmpty {
            lines.append("Collections merged: +\(merge.addedCollections.count) collection(s)")
        }
        if !merge.fieldsToFill.isEmpty {
            lines.append("Fields filled from duplicates: \(merge.fieldsToFill.keys.sorted().joined(separator: ", "))")
        }
        if !moved.isEmpty {
            lines.append("Child items moved: \(moved.map { "\($0.key) (\($0.itemType))" }.joined(separator: ", "))")
            lines.append("The kept item may now have the same file or note twice; no child item was compared or deleted.")
        }
        lines += ["", "Deleted \(duplicateKeys.count) duplicate(s): \(duplicateKeys.joined(separator: ", "))", "",
                  "Note: Zotero desktop will sync on next cycle to reflect changes locally."]
        return lines.joined(separator: "\n")
    }

    enum Step {
        case writingToKept, moving(String), checking, deleting
    }

    /// How far a merge came.
    struct Progress {
        let keepKey: String
        let toMove: [ZoteroServerItem]
        var step = Step.writingToKept
        var writtenToKept: [String] = []
        var moved: [ZoteroServerItem] = []
    }

    /// A merge that stopped after it had started to write.
    struct Stopped: LocalizedError {
        let progress: Progress
        let cause: Error

        /// The server answered that it did not do what the request asked. Any other failure leaves that open.
        private var isRefusal: Bool {
            switch cause as? ZoteroWebAPIError {
            case .versionConflict, .writeFailed: return true
            case .httpError(let status, _): return (400..<500).contains(status)
            default: return false
            }
        }

        var errorDescription: String? {
            let keepKey = progress.keepKey
            let doing: String, unknown: String?
            switch progress.step {
            case .writingToKept:
                (doing, unknown) = ("writing to the kept item \(keepKey)", "It is not known whether the server made this change.")
            case .moving(let key):
                (doing, unknown) = ("moving \(key) to \(keepKey)", "It is not known whether the server moved \(key).")
            case .checking:
                (doing, unknown) = ("checking the items again before the deletion", nil)
            case .deleting:
                (doing, unknown) = ("deleting the duplicates", "It is not known whether the server deleted them. Everything the merge keeps is on \(keepKey).")
            }
            var lines = ["The merge stopped while \(doing): \(cause.localizedDescription)"]
            if let unknown, !isRefusal { lines.append(unknown) }
            if case .deleting = progress.step, !isRefusal {} else { lines.append("Nothing was deleted by this merge.") }
            if !progress.writtenToKept.isEmpty {
                lines.append("Written to \(keepKey): \(progress.writtenToKept.joined(separator: ", "))")
            }
            if !progress.moved.isEmpty {
                lines.append("Moved to \(keepKey): \(progress.moved.map(\.key).joined(separator: ", "))")
            }
            let rest = progress.toMove.dropFirst(progress.moved.count)
            if !rest.isEmpty {
                lines.append("Not confirmed as moved: \(rest.map(\.key).joined(separator: ", "))")
            }
            lines.append("The same merge can be run again: it starts from what the server has then.")
            return lines.joined(separator: "\n")
        }
    }
}
