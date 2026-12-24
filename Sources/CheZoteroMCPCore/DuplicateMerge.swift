// Sources/CheZoteroMCPCore/DuplicateMerge.swift
//
// Merges duplicates into one item through the Zotero Web API.
// The server deletes every attachment and note below an item that it deletes, at once and not by way of the trash.
// So the duplicates are deleted last, in one request, and only when everything a merge keeps is on the kept item.

import Foundation

/// One merge. It writes in this order: the kept item, each child item, the deletion. It stops at the first step that
/// fails or whose result is unknown. Run again, the same merge starts from what the server has then.
struct DuplicateMerge {
    let api: ZoteroWebAPI
    let target: LibraryTarget
    let keepKey: String
    let duplicateKeys: [String]
    /// Opens every database that the Zotero app on this computer uses.
    let localDatabases: () throws -> [ZoteroReader]

    /// The Web API takes at most this many keys in one request.
    static let maximumDuplicates = 50

    /// - Parameter deleteKeys: A key that is listed twice counts once.
    init(api: ZoteroWebAPI, target: LibraryTarget, keepKey: String, deleteKeys: [String],
         localDatabases: @escaping () throws -> [ZoteroReader]) {
        self.api = api
        self.target = target
        self.keepKey = keepKey
        var seen = Set<String>()
        duplicateKeys = deleteKeys.filter { seen.insert($0).inserted }
        self.localDatabases = localDatabases
    }

    /// Returns the report of a merge that was completed. Throws `NotStarted` when it stopped before the first write, and
    /// `Stopped` when it stopped at a write or later.
    func run() async throws -> String {
        let (kept, duplicates, children, merge): Input
        do {
            (kept, duplicates, children, merge) = try await readEverything()
        } catch {
            throw NotStarted(cause: error)
        }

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

    private typealias CarriedOver = (addedTags: [[String: Any]], addedCollections: [String], fieldsToFill: [String: String])
    private typealias Input = (kept: ZoteroServerItem, duplicates: [ZoteroServerItem], children: [ZoteroServerItem], merge: CarriedOver)

    /// Everything a merge needs, from the server: the local database may not have the latest tags, collections, fields and
    /// child items, and what is missing here would be overwritten or deleted.
    private func readEverything() async throws -> Input {
        guard !duplicateKeys.contains(keepKey) else {
            throw Refusal("keep_key \(keepKey) is also in delete_keys, so the item to keep would be deleted.")
        }
        guard duplicateKeys.count <= Self.maximumDuplicates else {
            throw Refusal("One merge can delete at most \(Self.maximumDuplicates) duplicates, and delete_keys has \(duplicateKeys.count).")
        }
        let kept = try await keptItem()
        var duplicates: [ZoteroServerItem] = []
        for key in duplicateKeys { duplicates.append(try await mergeableItem(key)) }
        guard try await api.canReadNotes(target: target) else {
            throw Refusal("The API key has no access to notes, so notes of a duplicate would be deleted unseen. Allow it at https://www.zotero.org/settings/keys.")
        }
        try requireNothingUnsynced()
        var children: [ZoteroServerItem] = []
        for key in duplicateKeys { children += try await api.getChildren(itemKey: key, target: target).items }
        return (kept, duplicates, children, try DuplicateDetector.computeMerge(primary: kept, secondaries: duplicates))
    }

    /// Reads an item for a merge. A merge carries over tags, collections, fields and child items, so an attachment, note
    /// or annotation is refused: its file or text would be lost.
    private func mergeableItem(_ key: String) async throws -> ZoteroServerItem {
        let item = try await api.getItem(itemKey: key, target: target)
        if ["attachment", "note", "annotation"].contains(item.itemType) {
            throw Refusal("Item \(key) is of type \(item.itemType), which cannot be merged.")
        }
        return item
    }

    /// The kept item. In the trash it would disappear, with everything the merge put there, when the trash is emptied.
    private func keptItem() async throws -> ZoteroServerItem {
        let item = try await mergeableItem(keepKey)
        guard !item.isInTrash else { throw Refusal("The item to keep, \(keepKey), is in the trash. Take it out of the trash first.") }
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
                throw Refusal("\(duplicate.key) has child items again: \(below.items.map(\.key).joined(separator: ", ")).")
            }
        }
        for duplicate in duplicates {
            guard try await mergeableItem(duplicate.key).hasSameContent(as: duplicate) else {
                throw ItemChanged(key: duplicate.key)
            }
        }
        let left = try DuplicateDetector.computeMerge(primary: try await keptItem(), secondaries: duplicates)
        guard left.addedTags.isEmpty, left.addedCollections.isEmpty, left.fieldsToFill.isEmpty, let version = versions.first else {
            throw ItemChanged(key: keepKey)
        }
        try requireNothingUnsynced()
        return version
    }

    /// Stops when Zotero has changes that the server does not know and that the merge would lose. A child item of a
    /// duplicate cannot be moved, and Zotero deletes it with the duplicate at the next sync. A kept item that is in the
    /// trash of this computer stays there after the sync, with everything that the merge put on it.
    private func requireNothingUnsynced() throws {
        let childItems: [String], keptChanged: Bool
        do {
            let databases = try localDatabases()
            childItems = try databases.flatMap { database in
                try duplicateKeys.flatMap { try database.unsyncedChildKeys(itemKey: $0, target: target) }
            }
            keptChanged = try databases.contains { try $0.hasUnsyncedChanges(itemKey: keepKey, target: target) }
        } catch {
            // Syncing does not help when it is not certain which database Zotero uses; that error says what does.
            let advice = error is ZoteroProfiles.Unknown ? "" : " \(Self.howToSync)"
            throw Refusal("It is not known whether Zotero has changes that it has not synced yet: \(error.localizedDescription).\(advice)")
        }
        guard childItems.isEmpty else {
            throw Refusal("Zotero has not synced these child items of the duplicates yet, so they would be lost: \(childItems.joined(separator: ", ")). \(Self.howToSync)")
        }
        guard !keptChanged else {
            throw Refusal("Zotero has changes to the item to keep, \(keepKey), that it has not synced yet. If it is in the trash or deleted there, the merge would put everything on an item that disappears. \(Self.howToSync)")
        }
    }

    /// Zotero locks its database while it is open, so quitting it comes after the sync.
    static let howToSync = "First let Zotero sync, then quit Zotero, then merge."

    // MARK: - Reporting

    private func report(kept: ZoteroServerItem, merge: CarriedOver, moved: [ZoteroServerItem]) -> String {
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

    /// Why this merge must not be done, or not go on.
    private struct Refusal: LocalizedError {
        let errorDescription: String?
        init(_ reason: String) { errorDescription = reason }
    }

    /// A merge that stopped before its first write.
    struct NotStarted: LocalizedError {
        let cause: Error
        var errorDescription: String? { "\(cause.localizedDescription)\nNothing was changed." }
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

    /// A merge that stopped at a write or later.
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
            var mayBeDeleted = false
            if case .deleting = progress.step { mayBeDeleted = !isRefusal }
            if case .checking = progress.step, progress.writtenToKept.isEmpty, progress.moved.isEmpty {
                lines.append("Nothing was changed.")
            } else if !mayBeDeleted {
                lines.append("Nothing was deleted by this merge.")
            }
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
            lines.append(mayBeDeleted
                ? "If the duplicates are gone from the library, the merge is complete. If they are still there, run the same merge again."
                : "When the cause is gone, the same merge can be run again: it starts from what the server has then.")
            return lines.joined(separator: "\n")
        }
    }
}
