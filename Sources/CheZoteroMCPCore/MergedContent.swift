// Sources/CheZoteroMCPCore/MergedContent.swift
//
// What a merge of duplicates does with their content: tags, collections, fields, creators and relations.
// Attachments and notes are items of their own; see DuplicateMerge.swift.

import Foundation

/// Goes through everything that the server gives for each duplicate, not through a list of known fields: a value that the
/// kept item does not get is in one of the lists here, so it is never deleted without a word.
struct MergedContent {
    /// A value of a duplicate, for the caller to read.
    struct Value {
        let itemKey: String
        let field: String
        let value: Any

        /// Lines after the first are indented, because the content of an item must not look like a line of the report.
        var text: String {
            "\(itemKey) \(field): " + MergedContent.indented(MergedContent.text(of: value))
        }
    }

    static func indented(_ text: String) -> String { text.components(separatedBy: .newlines).joined(separator: "\n    ") }

    /// The new values of the kept item, each one complete. Empty when it has everything already.
    private(set) var changes: [String: Any] = [:]
    /// What `changes` takes from each duplicate, tags and collections too.
    private(set) var given: [Value] = []
    private(set) var addedTags: [String] = []
    private(set) var addedCollections: [String] = []
    /// The kept item has a value of its own, which stays.
    private(set) var different: [Value] = []
    /// The kept item cannot have the field, or not with these creator types.
    private(set) var withoutPlace: [Value] = []
    /// The caller does not want the field.
    private(set) var leftOut: [Value] = []

    private let kept: ZoteroServerItem
    private let duplicates: [ZoteroServerItem]
    private let leavingOut: Set<String>
    private let creatorTypes: Set<String>?

    /// Not content of its own, but what makes the item this item.
    private static let notFields: Set<String> = ["key", "version", "itemType", "dateAdded", "dateModified", "deleted", "parentItem"]
    /// They always take what the kept item does not have. No item type is without them.
    private static let lists: Set<String> = ["tags", "collections"]

    /// The names that a caller can leave out.
    static func fieldNames(of item: ZoteroServerItem) -> Set<String> { Set(item.data.keys).subtracting(notFields) }

    /// Works on the server's content, not the local database's, because the result is written back to the server.
    /// - Parameter creatorTypes: The creator types that the kept item can have, or nil when every duplicate has the same item type.
    init(kept: ZoteroServerItem, duplicates: [ZoteroServerItem], leavingOut: Set<String> = [], creatorTypes: Set<String>? = nil) throws {
        self.kept = kept
        self.duplicates = duplicates
        self.leavingOut = leavingOut
        self.creatorTypes = creatorTypes

        try addTags()
        try addCollections()

        let mergedKeys = [kept.key] + duplicates.map(\.key)
        for duplicate in duplicates {
            for field in Self.fieldNames(of: duplicate).subtracting(Self.lists).sorted() {
                let value = Value(itemKey: duplicate.key, field: field, value: duplicate.data[field]!)
                let keptValue = changes[field] ?? kept.data[field]
                if Self.isEmpty(value.value) || Self.isSame(value.value, keptValue) { continue }

                if leavingOut.contains(field) {
                    leftOut.append(value)
                } else if field == "relations" {
                    try addRelations(of: duplicate, to: kept, except: mergedKeys)
                } else if field == "extra", let text = value.value as? String, let keptText = keptValue as? String, !Self.isEmpty(keptText) {
                    addLines(of: text, to: keptText, from: duplicate.key)
                } else if let keptValue, !Self.isEmpty(keptValue) {
                    different.append(value)
                } else if field != "inPublications", keptValue != nil || duplicate.itemType == kept.itemType,
                          field != "creators" || Self.areCreators(value.value, of: creatorTypes) {
                    // The server lists every field of the item's type, empty ones too
                    write(value.value, for: value)
                } else {
                    withoutPlace.append(value)
                }
            }
        }
    }

    /// The only place that changes something of the kept item, so that `given` has all of it.
    private mutating func write(_ newValue: Any, for given: Value) {
        changes[given.field] = newValue
        self.given.append(given)
    }

    /// Whether the kept item is in My Publications, or may be. It is not in the trash: a merge does not start then.
    var isPublic: Bool { kept.isInPublications != false }

    /// The values that the merge writes to a public item, of duplicates that are not known to be public. Others can find a tag with
    /// the public search. They cannot see collections and relations, but the merge does not change a public item without a question.
    var madePublic: [Value] {
        guard isPublic else { return [] }
        let published = Set(duplicates.filter(\.isCertainlyPublic).map(\.key))
        return given.filter { !published.contains($0.itemKey) }
    }

    /// Whether one of these duplicates is in My Publications and in the trash, where nobody can see it.
    var givesFromPublishedTrash: Bool {
        let keys = Set(madePublic.map(\.itemKey))
        return duplicates.contains { keys.contains($0.key) && $0.isInPublications == true && $0.isInTrash }
    }

    /// The fields that `changes` writes; tags and collections are none.
    var changedFields: [String] { changes.keys.filter { !Self.lists.contains($0) }.sorted() }

    /// The values that the kept item could have or has otherwise, and that are lost with the duplicates.
    var notTaken: [Value] { leftOut + different }

    /// The same merge when the caller names these fields in `drop_fields` too. What an error proposes comes from here, so
    /// that it lists everything which the proposed merge loses.
    func leavingOutAlso(_ fields: [String]) throws -> MergedContent {
        try MergedContent(kept: kept, duplicates: duplicates, leavingOut: leavingOut.union(fields), creatorTypes: creatorTypes)
    }

    /// Whether the merge writes a relation to this item.
    func addsRelation(to itemKey: String) -> Bool {
        let relations = changes["relations"] as? [String: [String]] ?? [:]
        return relations.values.joined().contains { Self.isAddress($0, of: itemKey) }
    }

    /// Whether everything that `planned` puts on the kept item is there, and nothing of a duplicate is lost that it does not
    /// list. `self` is made from the kept item as it is after the write.
    func keepsEverything(that planned: MergedContent) -> Bool {
        func isListed(_ values: [Value], in planned: [Value]) -> Bool { Set(values.map(\.text)).isSubset(of: planned.map(\.text)) }
        return changes.isEmpty && withoutPlace.isEmpty && isListed(different, in: planned.different) && isListed(leftOut, in: planned.leftOut)
    }

    /// The server does not refuse an `author` where the item type has none: it stores another creator type instead.
    private static func areCreators(_ value: Any, of types: Set<String>?) -> Bool {
        guard let types else { return true }
        return (value as? [[String: Any]])?.allSatisfy { ($0["creatorType"] as? String).map(types.contains) ?? false } ?? false
    }

    // MARK: - Fields with several values

    /// A tag that several items have stays as the first one has it.
    private mutating func addTags() throws {
        var tags = try kept.tags()
        var names = Set(tags.compactMap { $0["tag"] as? String })
        for duplicate in duplicates {
            let new = try duplicate.tags().filter { ($0["tag"] as? String).map { names.insert($0).inserted } ?? false }
            if new.isEmpty { continue }
            let value = Value(itemKey: duplicate.key, field: "tags", value: new)
            if leavingOut.contains("tags") {
                leftOut.append(value)
            } else {
                tags += new
                write(tags, for: value)
                addedTags = (addedTags + new.compactMap { $0["tag"] as? String }).sorted()
            }
        }
    }

    private mutating func addCollections() throws {
        var collections = try kept.collections()
        for duplicate in duplicates {
            let new = try duplicate.collections().filter { !collections.contains($0) }
            if new.isEmpty { continue }
            let value = Value(itemKey: duplicate.key, field: "collections", value: new)
            if leavingOut.contains("collections") {
                leftOut.append(value)
            } else {
                collections += new
                write(collections, for: value)
                addedCollections += new
            }
        }
    }

    /// `extra` holds lines such as `Citation Key: smith2020`. A line that is missing is added; a line whose label the kept
    /// item has with another value is not, because a label is meant to be there once.
    private mutating func addLines(of text: String, to keptText: String, from itemKey: String) {
        func lines(_ text: String) -> [String] {
            text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        let keptLines = Set(lines(keptText))
        let keptLabels = Set(keptLines.compactMap(Self.label))
        let missing = lines(text).filter { !keptLines.contains($0) }
        let conflicts = missing.filter { Self.label($0).map(keptLabels.contains) ?? false }
        let added = missing.filter { !(Self.label($0).map(keptLabels.contains) ?? false) }

        if !added.isEmpty {
            write(([keptText] + added).joined(separator: "\n"), for: Value(itemKey: itemKey, field: "extra", value: added.joined(separator: "\n")))
        }
        if !conflicts.isEmpty { different.append(Value(itemKey: itemKey, field: "extra", value: conflicts.joined(separator: "\n"))) }
    }

    /// The part before the colon; the `https` of an address is not a label.
    private static func label(_ line: String) -> String? {
        guard let colon = line.firstIndex(of: ":"), !line[colon...].hasPrefix("://") else { return nil }
        return line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// Relations are addresses of other items. One that points at an item of this merge would point at the kept item
    /// itself, or at an item that is deleted.
    private mutating func addRelations(of duplicate: ZoteroServerItem, to kept: ZoteroServerItem, except mergedKeys: [String]) throws {
        let old = try (changes["relations"] as? [String: [String]]) ?? kept.relations()
        var new = old
        var added: [String: [String]] = [:]
        for (kind, addresses) in try duplicate.relations() {
            let missing = addresses.filter { address in
                !(old[kind] ?? []).contains(address) && !mergedKeys.contains { Self.isAddress(address, of: $0) }
            }
            if !missing.isEmpty {
                new[kind, default: []] += missing
                added[kind] = missing
            }
        }
        if !added.isEmpty { write(new, for: Value(itemKey: duplicate.key, field: "relations", value: added)) }
    }

    private static func isAddress(_ address: String, of itemKey: String) -> Bool { address.hasSuffix("/items/\(itemKey)") }

    // MARK: - Values

    private static func isEmpty(_ value: Any) -> Bool {
        switch value {
        case let text as String: return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case let list as [Any]: return list.isEmpty
        case let object as [String: Any]: return object.isEmpty
        case let flag as Bool: return !flag
        default: return value is NSNull
        }
    }

    /// The server stores a text without the spaces around it, so they do not make it another text.
    private static func isSame(_ value: Any, _ other: Any?) -> Bool {
        func trimmed(_ value: Any) -> NSObject {
            switch value {
            case let text as String: return text.trimmingCharacters(in: .whitespacesAndNewlines) as NSString
            case let list as [Any]: return list.map(trimmed) as NSArray
            case let object as [String: Any]: return object.mapValues(trimmed) as NSDictionary
            default: return value as? NSObject ?? NSNull()
            }
        }
        return other.map { trimmed(value).isEqual(trimmed($0)) } ?? false
    }

    private static func text(of value: Any) -> String {
        switch value {
        case let text as String: return text
        case let flag as Bool: return "\(flag)"
        case let tags as [[String: Any]] where tags.allSatisfy { $0["tag"] is String }:
            return tags.compactMap { $0["tag"] as? String }.joined(separator: ", ")
        case let creators as [[String: Any]]:
            return creators.map { creator in
                let name = ["firstName", "lastName", "name"].compactMap { creator[$0] as? String }.filter { !$0.isEmpty }.joined(separator: " ")
                return "\(name) (\(creator["creatorType"] as? String ?? "creator"))"
            }.joined(separator: "; ")
        default:
            let json = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys, .withoutEscapingSlashes])
            return json.flatMap { String(data: $0, encoding: .utf8) } ?? "\(value)"
        }
    }
}
