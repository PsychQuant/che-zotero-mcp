// Sources/CheZoteroMCPCore/DuplicateMerge.swift
//
// Merges duplicates into one item through the Zotero Web API.
// The server deletes every attachment and note below an item that it deletes, at once and not by way of the trash.
// So the duplicates are deleted last, in one request, and only when everything a merge keeps is on the kept item.

import Foundation

/// One merge. It writes in this order: the kept item, each child item, the deletion. It stops at the first step that
/// fails or whose result is unknown. Run again, the same merge starts from what the server has then.
struct DuplicateMerge: Sendable {
    let api: ZoteroWebAPI
    let target: LibraryTarget
    let keepKey: String
    let duplicateKeys: [String]
    /// Fields of the duplicates that the kept item must not get.
    let leavingOut: Set<String>
    /// The caller knows that something is in My Publications, which is public, and wants the merge.
    let publicationsAllowed: Bool
    /// Opens every database that the Zotero app on this computer uses.
    let localDatabases: @Sendable () throws -> [ZoteroReader]

    /// The Web API takes at most this many keys in one request.
    static let maximumDuplicates = 50

    /// - Parameter deleteKeys: A key that is listed twice counts once.
    init(api: ZoteroWebAPI, target: LibraryTarget, keepKey: String, deleteKeys: [String], leavingOut: Set<String> = [],
         publicationsAllowed: Bool = false, localDatabases: @escaping @Sendable () throws -> [ZoteroReader]) {
        self.api = api
        self.target = target
        self.keepKey = keepKey
        var seen = Set<String>()
        duplicateKeys = deleteKeys.filter { seen.insert($0).inserted }
        self.leavingOut = leavingOut
        self.publicationsAllowed = publicationsAllowed
        self.localDatabases = localDatabases
    }

    /// Returns the report of a merge that was completed. Throws `NotStarted` when it stopped before the first write, and
    /// `Stopped` when it stopped at a write or later.
    func run() async throws -> String {
        let (kept, duplicates, children, content): Input
        var progress: Progress
        do {
            (kept, duplicates, children, content) = try await readEverything()
            progress = Progress(keepKey: keepKey, toMove: children, refusedWrite: try adviceForRefusedWrite(content), notTaken: Self.notTaken(content))
        } catch {
            throw NotStarted(cause: error)
        }

        do {
            if !content.changes.isEmpty {
                progress.step = .writingToKept
                // One write for all changes to the kept item, with the version it was read at
                try await api.patchItem(itemKey: keepKey, fields: content.changes, version: kept.version, target: target)
                progress.writtenToKept = content.changes.keys.sorted()
            }
            for child in children {
                var version = child.version
                if content.addsRelation(to: child.key) {
                    progress.step = .readingAgain(child.key)
                    version = try await versionAfterNewRelation(child)
                }
                progress.step = .moving(child.key)
                try await api.patchItem(itemKey: child.key, fields: ["parentItem": keepKey], version: version, target: target)
                progress.moved.append(child)
            }
            progress.step = .checking
            let libraryVersion = try await versionWithNothingLeftToLose(duplicates, content)
            progress.step = .deleting
            try await api.deleteItems(itemKeys: duplicateKeys, libraryVersion: libraryVersion, target: target)
        } catch {
            throw Stopped(progress: progress, cause: error)
        }
        return report(kept: kept, content: content, progress: progress)
    }

    // MARK: - Reading

    private typealias Input = (kept: ZoteroServerItem, duplicates: [ZoteroServerItem], children: [ZoteroServerItem], content: MergedContent)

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
        let unknown = duplicates.reduce(leavingOut) { $0.subtracting(MergedContent.fieldNames(of: $1)) }
        guard unknown.isEmpty else {
            throw Refusal("drop_fields has names that are not fields of a duplicate: \(unknown.sorted().joined(separator: ", ")).")
        }
        let creatorTypes = duplicates.allSatisfy { $0.itemType == kept.itemType } ? nil : try await api.creatorTypes(of: kept.itemType)
        let content = try MergedContent(kept: kept, duplicates: duplicates, leavingOut: leavingOut, creatorTypes: creatorTypes)
        guard try await api.canReadNotes(target: target) else {
            throw Refusal("The API key has no access to notes, so notes of a duplicate would be deleted unseen. Allow it at https://www.zotero.org/settings/keys.")
        }
        try requireNothingUnsynced()
        var children: [ZoteroServerItem] = []
        for key in duplicateKeys { children += try await api.getChildren(itemKey: key, target: target).items }
        let published = publicationsAllowed ? [] : try await inPublications([kept] + duplicates, children: children)
        try requireNothingToDecide(content, kept: kept, children: children, published: published, creatorTypes: creatorTypes)
        return (kept, duplicates, children, content)
    }

    /// The items of the merge, and everything below them, that are in My Publications or that the server gives no clear answer about.
    /// The trash makes no difference: an item keeps its place in My Publications there and has it again when it is taken out.
    private func inPublications(_ items: [ZoteroServerItem], children: [ZoteroServerItem]) async throws -> [ZoteroServerItem] {
        let below = try await api.getChildren(itemKey: keepKey, target: target).items + children
        var all = items + below
        for child in below {
            do {
                all += try await api.getChildren(itemKey: child.key, target: target).items
            } catch ZoteroWebAPIError.httpError(400, _) where child.itemType == "attachment" && !Self.canHaveAnnotations(child) {
                // Nothing can be below it
            }
        }
        return all.filter { $0.isInPublications != false }
    }

    /// The server answers 400 to a request for what is below any other attachment.
    private static func canHaveAnnotations(_ attachment: ZoteroServerItem) -> Bool {
        attachment.data["linkMode"] as? String != "linked_url"
            && ["application/pdf", "application/epub+zip", "text/html"].contains(attachment.data["contentType"] as? String)
    }

    /// The server gives an item a new version when another item gets a relation to it, and it adds the relation there too.
    private func versionAfterNewRelation(_ child: ZoteroServerItem) async throws -> Int {
        let now = try await api.getItem(itemKey: child.key, target: target)
        guard now.hasSameContent(as: child, except: ["relations"]) else { throw ItemChanged(key: child.key) }
        return now.version
    }

    /// A value that the kept item cannot have is lost with its duplicate. When something is in My Publications, which is public,
    /// others may see what the kept item has after the merge. Both are for the caller to decide.
    private func requireNothingToDecide(_ content: MergedContent, kept: ZoteroServerItem, children: [ZoteroServerItem],
                                        published: [ZoteroServerItem], creatorTypes: Set<String>?) throws {
        let withoutPlace = content.withoutPlace
        guard !withoutPlace.isEmpty || !published.isEmpty else { return }
        var lines: [String] = [], choices: [String] = [], others: [String] = []
        if !withoutPlace.isEmpty {
            lines.append("The item to keep, \(keepKey) (\(kept.itemType)), cannot have these values of the duplicates, so they would be lost:")
            lines += Self.list(withoutPlace)
            if let creatorTypes, withoutPlace.contains(where: { $0.field == "creators" }) {
                lines.append("An item of type \(kept.itemType) can have these creator types: \(creatorTypes.sorted().joined(separator: ", ")).")
            }
            let fields = leavingOut.union(withoutPlace.map(\.field)).sorted()
            // Next to something public, such a note could publish the value.
            let first = published.isEmpty && !publicationsAllowed ? ", or after you wrote them into a field that the kept item has, such as extra" : ""
            choices += ["- Keep another one of the items.",
                        "- When the user agrees to lose the values\(first), run the same merge with drop_fields: [\(fields.map { "\"\($0)\"" }.joined(separator: ", "))]."]
            let listed = Self.list(withoutPlace)
            others = Self.list(try content.leavingOutAlso(fields).notTaken).filter { !listed.contains($0) }
            if !others.isEmpty { others.insert("A merge with these drop_fields also does not take over these values of the duplicates, so they would be lost too:", at: 0) }
        }
        if !published.isEmpty {
            lines.append("These are in My Publications, which is public, or the server gives no clear answer about that:")
            lines += published.map(description)
            if !content.given.isEmpty { lines += ["The merge would write these values of the duplicates to \(keepKey):"] + Self.list(content.given) }
            if !children.isEmpty {
                lines.append("The merge would move these attachments and notes to \(keepKey), with everything below them:")
                lines += children.map { "- \($0.key) (\($0.itemType)) of \($0.data["parentItem"] as? String ?? "a duplicate")" }
            }
            lines.append("Others may then be able to see everything that \(keepKey) has after the merge, what it has now included, and everything that is moved to it.")
            if content.given.contains(where: { ["collections", "relations"].contains($0.field) }) {
                lines.append("Zotero does not show others the collections and the related items.")
            }
            lines.append("The merge puts nothing into My Publications.")
            let leaving = published.map(\.key).filter(duplicateKeys.contains)
            if !leaving.isEmpty {
                lines.append("It deletes the duplicates, so these are not in My Publications any more afterwards: \(leaving.joined(separator: ", ")).")
                if kept.isInPublications != true {
                    lines.append("\(keepKey) does not take their place there; zotero_set_in_my_publications can put it there after the merge.")
                }
            }
            choices += ["- To keep everything private, take everything that is listed as in My Publications or without a clear answer out of it (zotero_set_in_my_publications with in_publications: false, for each key), then run the same merge again.",
                        "- When the user agrees to all of this, run the same merge with allow_my_publications: true. Name a field that the user does not want there in drop_fields too; its values are lost."]
        }
        throw Refusal((lines + ["Ask the user what to do:"] + choices + others).joined(separator: "\n"))
    }

    /// What the caller needs to find an item, attachment or note.
    private func description(of item: ZoteroServerItem) -> String {
        let place: String
        switch item.key {
        case keepKey: place = "the item to keep"
        case let key where duplicateKeys.contains(key): place = "a duplicate"
        default: place = "below \(item.data["parentItem"] as? String ?? "one of the items")"
        }
        return "- \(item.key) (\(item.itemType)), \(place)\(item.isInTrash ? ", in the trash" : "")\(item.isInPublications == nil ? ", no clear answer" : "")"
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
        guard !item.isInTrash else { throw Refusal("The item to keep, \(keepKey), is in the trash, or the server gives no clear answer about that. Take it out of the trash first.") }
        return item
    }

    /// Makes sure that the kept item has everything a merge keeps, and returns the version of the library for the deletion.
    /// It is the version of the first answer here: a change that these reads do not show makes the deletion fail.
    private func versionWithNothingLeftToLose(_ duplicates: [ZoteroServerItem], _ content: MergedContent) async throws -> Int {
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
        let left = try MergedContent(kept: try await keptItem(), duplicates: duplicates, leavingOut: leavingOut)
        guard left.keepsEverything(that: content), let version = versions.first else {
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

    private static func list(_ values: [MergedContent.Value]) -> [String] { values.map { "- \($0.text)" } }

    /// What to say when the server refuses the write to the kept item as not valid. It does not say which value it means
    /// in a form that a program can rely on, so this lists what is lost when the caller leaves out every field of the write.
    private func adviceForRefusedWrite(_ content: MergedContent) throws -> [String] {
        let fields = content.changedFields
        guard !fields.isEmpty else { return [] }
        return ["The merge tried to write these fields of \(keepKey): \(fields.joined(separator: ", ")). With all of them in drop_fields, it would lose these values of the duplicates:"]
            + Self.list(try content.leavingOutAlso(fields).notTaken)
            + ["When the server does not accept the value of one field for this type of item, \(publicationsAllowed ? "" : "write what you want to keep into \(keepKey) first, or ")add only that field to drop_fields: then this field of every duplicate is left out and lost."]
    }

    /// The values of the duplicates that the kept item does not get.
    private static func notTaken(_ content: MergedContent) -> [String] {
        func section(_ title: String, _ values: [MergedContent.Value]) -> [String] {
            values.isEmpty ? [] : [title] + list(values)
        }
        return section("The kept item keeps what it has in these fields. The duplicates had:", content.different)
            + section("Left out because drop_fields names them:", content.leftOut)
    }

    private func report(kept: ZoteroServerItem, content: MergedContent, progress: Progress) -> String {
        var lines = ["## Merge Result", "Keeping: [\(keepKey)] \(MergedContent.indented(kept.title ?? "(untitled)"))", ""]
        if !content.addedTags.isEmpty {
            lines.append("Tags merged: +\(MergedContent.indented(content.addedTags.joined(separator: ", ")))")
        }
        if !content.addedCollections.isEmpty {
            lines.append("Collections merged: +\(content.addedCollections.count) collection(s)")
        }
        if !content.changedFields.isEmpty {
            lines.append("Fields filled or extended from duplicates: \(content.changedFields.joined(separator: ", "))")
        }
        lines += progress.notTaken
        if !progress.moved.isEmpty {
            lines.append("Child items moved: \(progress.moved.map { "\($0.key) (\($0.itemType))" }.joined(separator: ", "))")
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
        case writingToKept, readingAgain(String), moving(String), checking, deleting
    }

    /// How far a merge came.
    struct Progress {
        let keepKey: String
        let toMove: [ZoteroServerItem]
        /// What to say when the server refuses the write to the kept item as not valid.
        let refusedWrite: [String]
        /// The values that are lost with the duplicates, for the caller to read.
        let notTaken: [String]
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
            case .readingAgain(let key):
                (doing, unknown) = ("reading \(key) again before moving it", nil)
            case .moving(let key):
                (doing, unknown) = ("moving \(key) to \(keepKey)", "It is not known whether the server moved \(key).")
            case .checking:
                (doing, unknown) = ("checking the items again before the deletion", nil)
            case .deleting:
                (doing, unknown) = ("deleting the duplicates", "It is not known whether the server deleted them. Everything the merge keeps is on \(keepKey).")
            }
            var lines = ["The merge stopped while \(doing): \(cause.localizedDescription)"]
            if let unknown, !isRefusal { lines.append(unknown) }
            if case .writingToKept = progress.step, case .httpError(400, _)? = cause as? ZoteroWebAPIError {
                lines += progress.refusedWrite
            }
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
            if mayBeDeleted { lines += progress.notTaken }
            lines.append(mayBeDeleted
                ? "If the duplicates are gone from the library, the merge is complete. If they are still there, run the same merge again."
                : "When the cause is gone, the same merge can be run again: it starts from what the server has then.")
            return lines.joined(separator: "\n")
        }
    }
}
