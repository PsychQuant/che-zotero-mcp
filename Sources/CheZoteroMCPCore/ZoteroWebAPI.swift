// Sources/CheZoteroMCPCore/ZoteroWebAPI.swift
//
// Zotero Web API v3 client for write operations.
// Requires ZOTERO_API_KEY environment variable.
// Read operations use ZoteroReader (local SQLite), write operations use this client.
// https://www.zotero.org/support/dev/web_api/v3/basics

import Foundation
import CommonCrypto

// MARK: - Data Models

public struct ZoteroAPIItem: Codable {
    public let key: String
    public let version: Int
    public let data: ZoteroAPIItemData
}

public struct ZoteroAPIItemData: Codable {
    public let key: String
    public let version: Int
    public let itemType: String
    public let title: String?
    public let creators: [ZoteroAPICreator]?
    public let abstractNote: String?
    public let publicationTitle: String?
    public let date: String?
    public let DOI: String?
    public let url: String?
    public let volume: String?
    public let issue: String?
    public let pages: String?
    public let tags: [ZoteroAPITag]?
    public let collections: [String]?
}

public struct ZoteroAPICreator: Codable {
    public let creatorType: String
    public let firstName: String?
    public let lastName: String?
    public let name: String?  // for single-field names (e.g. institutions)

    public init(creatorType: String = "author", firstName: String?, lastName: String?, name: String? = nil) {
        self.creatorType = creatorType
        self.firstName = firstName
        self.lastName = lastName
        self.name = name
    }
}

public struct ZoteroAPITag: Codable {
    public let tag: String
    public let type: Int?

    public init(tag: String, type: Int? = nil) {
        self.tag = tag
        self.type = type
    }
}

// Write response envelope
struct WriteResponse: Codable {
    let successful: [String: WriteResponseItem]?
    let unchanged: [String: String]?
    let failed: [String: WriteResponseError]?
}

struct WriteResponseItem: Codable {
    let key: String
    let version: Int
    let data: [String: AnyCodable]?
}

struct WriteResponseError: Codable {
    let key: String?
    let code: Int
    let message: String
}

// MARK: - Library Target

/// Specifies which library to operate on: personal or a group library.
public enum LibraryTarget {
    case user
    case group(Int) // groupID
}

// MARK: - Server Item

/// One answer of the server about an item: its content and the version number that belongs to it.
public struct ZoteroServerItem {
    public let key: String
    public let version: Int
    public let data: [String: Any]

    public var itemType: String { data["itemType"] as? String ?? "" }
    public var title: String? { data["title"] as? String }
    /// Whether the item is in the trash. The server names it only for an item that is there; an answer that is not clear counts as yes.
    var isInTrash: Bool {
        guard let answer = data["deleted"] else { return false }
        return answer as? Int != 0
    }
    /// Whether the item is in My Publications. The server names it only for an item that is there; nil when it gives another
    /// answer than true or false. A number is another answer, although Swift would convert 0 and 1.
    var isInPublications: Bool? {
        guard let answer = data["inPublications"] else { return false }
        return CFGetTypeID(answer as CFTypeRef) == CFBooleanGetTypeID() ? answer as? Bool : nil
    }
    /// Whether it is certain that everybody can see the item. The public pages of My Publications show nothing that is in the trash.
    var isCertainlyPublic: Bool { isInPublications == true && !isInTrash }

    /// Whether another answer has the same content, whatever its version number is.
    func hasSameContent(as other: ZoteroServerItem, except fields: Set<String> = []) -> Bool {
        func content(_ item: ZoteroServerItem) -> NSDictionary { item.data.filter { $0.key != "version" && !fields.contains($0.key) } as NSDictionary }
        return content(self) == content(other)
    }

    /// Throws when the server gave no list (a child item has none), because an empty list would remove the item from all.
    public func collections() throws -> [String] {
        guard let collections = data["collections"] as? [String] else {
            throw ZoteroWebAPIError.writeFailed("the server gives no collections for item \(key) (an attachment or note below another item has none), so nothing was written.")
        }
        return collections
    }

    /// The tags as the server gave them: an automatic tag has a `type` that a write must send back.
    public func tags() throws -> [[String: Any]] {
        guard let tags = data["tags"] as? [[String: Any]] else {
            throw ZoteroWebAPIError.writeFailed("the server gives no tags for item \(key), so nothing was written.")
        }
        return tags
    }

    /// The addresses of related items by kind. The server gives one address as a text and several as a list.
    func relations() throws -> [String: [String]] {
        guard let relations = data["relations"], (relations as? [Any])?.isEmpty != true else { return [:] }
        guard let relations = relations as? [String: Any] else { throw unreadableRelations }
        return try relations.mapValues {
            guard let addresses = $0 as? [String] ?? ($0 as? String).map({ [$0] }) else { throw unreadableRelations }
            return addresses
        }
    }

    private var unreadableRelations: ZoteroWebAPIError {
        .writeFailed("the relations that the server gives for item \(key) cannot be read, so nothing was written.")
    }
}

// MARK: - ZoteroWebAPI

public class ZoteroWebAPI {
    private let baseURL: String
    private let apiKey: String
    private let userId: Int
    private let session: URLSession
    private let doiIndex = DOIIndex()

    /// Initialize with API key and auto-resolved userId.
    /// Use `ZoteroWebAPI.create(apiKey:)` for async initialization.
    private convenience init(apiKey: String, userId: Int) {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        self.init(apiKey: apiKey, userId: userId, baseURL: "https://api.zotero.org", session: URLSession(configuration: config))
    }

    /// Tests pass the address and the session of a fake server.
    init(apiKey: String, userId: Int, baseURL: String, session: URLSession) {
        self.apiKey = apiKey
        self.userId = userId
        self.baseURL = baseURL
        self.session = session
    }

    /// Create a ZoteroWebAPI instance, resolving userId from the API key.
    public static func create(apiKey: String) async throws -> ZoteroWebAPI {
        let userId = try await resolveUserId(apiKey: apiKey)
        return ZoteroWebAPI(apiKey: apiKey, userId: userId)
    }

    /// Create from environment variable ZOTERO_API_KEY.
    public static func createFromEnvironment() async throws -> ZoteroWebAPI {
        guard let apiKey = ProcessInfo.processInfo.environment["ZOTERO_API_KEY"],
              !apiKey.isEmpty else {
            throw ZoteroWebAPIError.missingAPIKey
        }
        return try await create(apiKey: apiKey)
    }

    // MARK: - User ID Resolution

    private static func resolveUserId(apiKey: String) async throws -> Int {
        let url = URL(string: "https://api.zotero.org/keys/\(apiKey)")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("3", forHTTPHeaderField: "Zotero-API-Version")
        request.setValue(apiKey, forHTTPHeaderField: "Zotero-API-Key")

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw ZoteroWebAPIError.networkError("Invalid response")
        }
        guard httpResponse.statusCode == 200 else {
            throw ZoteroWebAPIError.authenticationFailed("HTTP \(httpResponse.statusCode)")
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let userId = json["userID"] as? Int else {
            throw ZoteroWebAPIError.authenticationFailed("Cannot parse userId from key info")
        }

        return userId
    }

    // MARK: - Library Path

    /// Returns the API path prefix for a library target.
    func libraryPath(for target: LibraryTarget = .user) -> String {
        switch target {
        case .user:
            return "/users/\(userId)"
        case .group(let groupId):
            return "/groups/\(groupId)"
        }
    }

    // MARK: - Groups

    /// List all groups the user has access to.
    public func listGroups() async throws -> [(groupID: Int, name: String, memberCount: Int)] {
        let url = URL(string: "\(baseURL)/users/\(userId)/groups")!
        var request = makeRequest(method: "GET", url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw ZoteroWebAPIError.httpError(code, "Failed to list groups")
        }

        guard let groups = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }

        return groups.compactMap { group in
            guard let id = group["id"] as? Int,
                  let groupData = group["data"] as? [String: Any],
                  let name = groupData["name"] as? String else { return nil }
            let memberCount = (groupData["members"] as? [Any])?.count ?? 0
            return (groupID: id, name: name, memberCount: memberCount)
        }
    }

    // MARK: - Collections

    /// Create a new collection (idempotent: skips if same name exists at same level).
    public func createCollection(name: String, parentKey: String? = nil, target: LibraryTarget = .user) async throws -> (key: String, version: Int, isDuplicate: Bool) {
        // Idempotency check: search for existing collection with same name at same level
        if let existing = try await findCollection(name: name, parentKey: parentKey, target: target) {
            return (key: existing.key, version: existing.version, isDuplicate: true)
        }

        var collectionData: [String: Any] = ["name": name]
        collectionData["parentCollection"] = parentKey ?? false

        let result = try await post(path: "\(libraryPath(for: target))/collections", body: [collectionData])

        guard let successful = result["successful"] as? [String: Any],
              let first = successful["0"] as? [String: Any],
              let key = first["key"] as? String,
              let version = first["version"] as? Int else {
            // Check for failure
            if let failed = result["failed"] as? [String: Any],
               let firstFail = failed["0"] as? [String: Any],
               let message = firstFail["message"] as? String {
                throw ZoteroWebAPIError.writeFailed(message)
            }
            throw ZoteroWebAPIError.writeFailed("Unknown error creating collection")
        }

        return (key: key, version: version, isDuplicate: false)
    }

    /// A collection with this name at this place. One in the trash does not count.
    private func findCollection(name: String, parentKey: String?, target: LibraryTarget) async throws -> (key: String, version: Int)? {
        let parentKey = parentKey == "" ? nil : parentKey
        return try await whileNothingIsCreated(ifItFails: "collection \"\(name)\"") {
            let collections = try await readAll("\(libraryPath(for: target))/collections", what: "the collections") { $0 }.entries
            let found = collections.first {
                $0.data["name"] as? String == name && $0.data["parentCollection"] as? String == parentKey && $0.data["deleted"] as? Bool != true
            }
            return found.map { ($0.key, $0.version) }
        }
    }

    /// Delete a collection.
    public func deleteCollection(collectionKey: String, version: Int, target: LibraryTarget = .user) async throws {
        try await delete(path: "\(libraryPath(for: target))/collections/\(checked(collectionKey))", version: version)
    }

    // MARK: - Items

    /// Create a new item with explicit fields.
    public func createItem(_ itemData: [String: Any], target: LibraryTarget = .user) async throws -> (key: String, version: Int) {
        let result = try await post(path: "\(libraryPath(for: target))/items", body: [itemData])

        guard let successful = result["successful"] as? [String: Any],
              let first = successful["0"] as? [String: Any],
              let key = first["key"] as? String,
              let version = first["version"] as? Int else {
            if let failed = result["failed"] as? [String: Any],
               let firstFail = failed["0"] as? [String: Any],
               let message = firstFail["message"] as? String {
                throw ZoteroWebAPIError.writeFailed(message)
            }
            throw ZoteroWebAPIError.writeFailed("Unknown error creating item")
        }

        return (key: key, version: version)
    }

    /// Create a journal article item from structured data.
    public func createJournalArticle(
        title: String,
        creators: [ZoteroAPICreator] = [],
        abstractNote: String? = nil,
        publicationTitle: String? = nil,
        date: String? = nil,
        doi: String? = nil,
        url: String? = nil,
        volume: String? = nil,
        issue: String? = nil,
        pages: String? = nil,
        tags: [String] = [],
        collectionKeys: [String] = [],
        target: LibraryTarget = .user
    ) async throws -> (key: String, version: Int) {
        var itemData: [String: Any] = [
            "itemType": "journalArticle",
            "title": title,
        ]

        if !creators.isEmpty {
            itemData["creators"] = creators.map { creator -> [String: Any] in
                var dict: [String: Any] = ["creatorType": creator.creatorType]
                if let firstName = creator.firstName { dict["firstName"] = firstName }
                if let lastName = creator.lastName { dict["lastName"] = lastName }
                if let name = creator.name { dict["name"] = name }
                return dict
            }
        }

        if let v = abstractNote { itemData["abstractNote"] = v }
        if let v = publicationTitle { itemData["publicationTitle"] = v }
        if let v = date { itemData["date"] = v }
        if let v = doi { itemData["DOI"] = v }
        if let v = url { itemData["url"] = v }
        if let v = volume { itemData["volume"] = v }
        if let v = issue { itemData["issue"] = v }
        if let v = pages { itemData["pages"] = v }

        if !tags.isEmpty {
            itemData["tags"] = tags.map { ["tag": $0] }
        }
        if !collectionKeys.isEmpty {
            itemData["collections"] = collectionKeys
        }

        return try await createItem(itemData, target: target)
    }

    /// Update fields on an item (PATCH). A field that is a list, such as tags or collections, replaces the whole list:
    /// build it from `getItem`, and pass the version of that same answer. A value from the local database may be out of date.
    public func patchItem(itemKey: String, fields: [String: Any], version: Int, target: LibraryTarget = .user) async throws {
        try await patch(path: "\(libraryPath(for: target))/items/\(checked(itemKey))", body: fields, version: version)
    }

    /// Delete an item.
    public func deleteItem(itemKey: String, version: Int, target: LibraryTarget = .user) async throws {
        try await delete(path: "\(libraryPath(for: target))/items/\(checked(itemKey))", version: version)
    }

    /// Delete up to 50 items in one request: all of them or none. The server deletes everything below them too.
    /// - Parameter libraryVersion: The server refuses when anything in the library changed after this version.
    func deleteItems(itemKeys: [String], libraryVersion: Int, target: LibraryTarget = .user) async throws {
        let keys = try itemKeys.map(checked).joined(separator: ",")
        try await delete(path: "\(libraryPath(for: target))/items?itemKey=\(keys)", version: libraryVersion)
    }

    /// Get a collection's current version from the API (needed for updates).
    public func getCollectionVersion(collectionKey: String, target: LibraryTarget = .user) async throws -> Int {
        let url = try URL(string: "\(baseURL)\(libraryPath(for: target))/collections/\(checked(collectionKey))")!
        var request = makeRequest(method: "GET", url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            throw ZoteroWebAPIError.networkError("Failed to get collection version")
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let version = json["version"] as? Int else {
            throw ZoteroWebAPIError.networkError("Cannot parse collection version")
        }

        return version
    }

    /// An item's content on the server, together with the version number that a write based on it has to carry.
    public func getItem(itemKey: String, target: LibraryTarget = .user) async throws -> ZoteroServerItem {
        let url = try URL(string: "\(baseURL)\(libraryPath(for: target))/items/\(checked(itemKey))")!
        var request = makeRequest(method: "GET", url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw ZoteroWebAPIError.networkError("Invalid response")
        }
        guard httpResponse.statusCode == 200 else {
            throw ZoteroWebAPIError.httpError(httpResponse.statusCode, "cannot read item \(itemKey)")
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let version = json["version"] as? Int,
              let fields = json["data"] as? [String: Any] else {
            throw ZoteroWebAPIError.networkError("Cannot parse item \(itemKey)")
        }

        return ZoteroServerItem(key: itemKey, version: version, data: fields)
    }

    /// The creator types that an item of this type can have, such as `author` and `editor`.
    func creatorTypes(of itemType: String) async throws -> Set<String> {
        var address = URLComponents(string: "\(baseURL)/itemTypeCreatorTypes")!
        address.queryItems = [URLQueryItem(name: "itemType", value: itemType)]
        let (data, response) = try await session.data(for: makeRequest(method: "GET", url: address.url!))
        guard let httpResponse = response as? HTTPURLResponse else {
            throw ZoteroWebAPIError.networkError("Invalid response")
        }
        guard httpResponse.statusCode == 200 else {
            throw ZoteroWebAPIError.httpError(httpResponse.statusCode, "cannot read the creator types of \(itemType)")
        }
        guard let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw ZoteroWebAPIError.networkError("Cannot parse the creator types of \(itemType)")
        }
        return Set(list.compactMap { $0["creatorType"] as? String })
    }

    /// All attachments and notes below an item, those in the trash too, with the version of the library they were read at.
    /// Throws when the answers do not add up to a complete list.
    func getChildren(itemKey: String, target: LibraryTarget = .user) async throws -> (items: [ZoteroServerItem], libraryVersion: Int) {
        let path = try "\(libraryPath(for: target))/items/\(checked(itemKey))/children"
        let what = "the child items of \(itemKey)"
        guard let (items, version) = try await readOnce(path, query: "includeTrashed=1", what: what, keep: { $0 }) else { throw ItemChanged(key: itemKey) }
        for item in items {
            guard item.data["parentItem"] as? String == itemKey else { throw ZoteroWebAPIError.networkError("Cannot parse \(what)") }
            _ = try checked(item.key)
        }
        return (items, version)
    }

    // MARK: - Whole lists

    /// Every page of a list, read again from the start when the library changes in the meantime. `keep` says what is needed of an entry.
    private func readAll<Kept>(
        _ path: String, query: String = "", what: String, keep: (ZoteroServerItem) -> Kept
    ) async throws -> (entries: [Kept], libraryVersion: Int) {
        for _ in 1...3 {
            if let list = try await readOnce(path, query: query, what: what, keep: keep) { return list }
        }
        throw ZoteroWebAPIError.networkError("The library changed every time \(what) were read")
    }

    /// Every page of a list with the version of the library it was read at, or nil when the library changed between two pages:
    /// an entry could then be on none of them. Throws when the pages do not add up to a complete list.
    private func readOnce<Kept>(
        _ path: String, query: String, what: String, keep: (ZoteroServerItem) -> Kept
    ) async throws -> (entries: [Kept], libraryVersion: Int)? {
        var entries: [Kept] = []
        var keys = Set<String>()
        var first: (total: Int, version: Int)?
        while true {
            let parameters = [query, "limit=100", "start=\(entries.count)"].filter { !$0.isEmpty }.joined(separator: "&")
            let (data, response) = try await session.data(for: makeRequest(method: "GET", url: URL(string: "\(baseURL)\(path)?\(parameters)")!))
            guard let httpResponse = response as? HTTPURLResponse else {
                throw ZoteroWebAPIError.networkError("Invalid response")
            }
            guard httpResponse.statusCode == 200 else {
                throw ZoteroWebAPIError.httpError(httpResponse.statusCode, "cannot read \(what)")
            }
            guard let total = httpResponse.value(forHTTPHeaderField: "Total-Results").flatMap({ Int($0) }),
                  let version = httpResponse.value(forHTTPHeaderField: "Last-Modified-Version").flatMap({ Int($0) }),
                  let page = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
                throw ZoteroWebAPIError.networkError("Cannot parse \(what)")
            }
            let (firstTotal, firstVersion) = first ?? (total, version)
            guard version == firstVersion else { return nil }
            first = (firstTotal, firstVersion)
            for entry in page {
                guard let key = entry["key"] as? String, let entryVersion = entry["version"] as? Int, let fields = entry["data"] as? [String: Any] else {
                    throw ZoteroWebAPIError.networkError("Cannot parse \(what)")
                }
                guard keys.insert(key).inserted else {
                    throw ZoteroWebAPIError.networkError("The list of \(what) is not complete")
                }
                entries.append(keep(ZoteroServerItem(key: key, version: entryVersion, data: fields)))
            }
            if entries.count < firstTotal, !page.isEmpty { continue }
            guard total == firstTotal, entries.count == total else {
                throw ZoteroWebAPIError.networkError("The list of \(what) is not complete")
            }
            return (entries, version)
        }
    }

    /// Whether the key can read notes. Without that permission the server leaves notes out of every list and count, but it
    /// still deletes them together with the item above them. Access to a group library always includes its notes.
    func canReadNotes(target: LibraryTarget = .user) async throws -> Bool {
        guard case .user = target else { return true }
        let (data, response) = try await session.data(for: makeRequest(method: "GET", url: URL(string: "\(baseURL)/keys/current")!))
        guard let httpResponse = response as? HTTPURLResponse else {
            throw ZoteroWebAPIError.networkError("Invalid response")
        }
        guard httpResponse.statusCode == 200 else {
            throw ZoteroWebAPIError.httpError(httpResponse.statusCode, "cannot read the permissions of the API key")
        }
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let user = (json?["access"] as? [String: Any])?["user"] as? [String: Any]
        return user?["notes"] as? Bool ?? false
    }

    public func getItemVersion(itemKey: String, target: LibraryTarget = .user) async throws -> Int {
        try await getItem(itemKey: itemKey, target: target).version
    }

    // MARK: - My Publications

    /// Add or remove an item from "My Publications" by setting inPublications flag.
    public func setInPublications(itemKey: String, inPublications: Bool, version: Int) async throws {
        let body: [String: Any] = ["inPublications": inPublications]
        try await patch(path: "/users/\(userId)/items/\(checked(itemKey))", body: body, version: version)
    }

    // MARK: - My Publications (Web API fallback)

    /// Get items in "My Publications" via Zotero Web API.
    /// Endpoint: GET /users/{userId}/publications/items
    public func getMyPublications(limit: Int = 100) async throws -> [ZoteroAPIItem] {
        var components = URLComponents(string: "\(baseURL)/users/\(userId)/publications/items")!
        components.queryItems = [
            URLQueryItem(name: "itemType", value: "-attachment || note"),
            URLQueryItem(name: "limit", value: String(min(limit, 100))),
            URLQueryItem(name: "sort", value: "dateModified"),
            URLQueryItem(name: "direction", value: "desc"),
        ]

        var request = makeRequest(method: "GET", url: components.url!)
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw ZoteroWebAPIError.httpError(code, "Failed to fetch publications")
        }

        return try JSONDecoder().decode([ZoteroAPIItem].self, from: data)
    }

    // MARK: - Search (for idempotency)

    /// An item with this DOI that is not in the trash. The server has no search for a DOI (its quick search looks at titles, creators
    /// and years), so the first call reads all items of the library, and a later one only those that changed since then.
    /// Throws when that is not possible: nil means that there is no such item, or that the text is not a DOI.
    public func searchItemByDOI(doi: String, target: LibraryTarget = .user) async throws -> (key: String, version: Int)? {
        let wanted = DOIIndex.normalized(doi)
        guard !wanted.isEmpty else { return nil }
        let path = "\(libraryPath(for: target))/items"
        return try await whileNothingIsCreated(ifItFails: "an item with DOI \(doi)") {
            let known = await doiIndex.version(of: path)
            let changed = try await readAll(path, query: "itemType=-attachment%20%7C%7C%20note&since=\(known)", what: "the items") {
                (key: $0.key, dois: DOIIndex.dois(of: $0))
            }
            await doiIndex.add(changed.entries, to: path, version: changed.libraryVersion)
            for key in await doiIndex.keys(of: path, with: wanted) {
                // The list of changes does not name an item that was deleted or put in the trash.
                do {
                    let item = try await getItem(itemKey: key, target: target)
                    if item.data["deleted"] as? Bool != true, DOIIndex.dois(of: item).contains(wanted) { return (key, item.version) }
                } catch ZoteroWebAPIError.httpError(404, _) {}
            }
            return nil
        }
    }

    /// Runs the check for something that exists already. When it fails the caller creates nothing, and the error says so.
    private func whileNothingIsCreated<Found>(ifItFails what: String, _ check: () async throws -> Found) async throws -> Found {
        do {
            return try await check()
        } catch {
            throw DuplicateCheckFailed(what: what, reason: error.localizedDescription)
        }
    }

    // MARK: - Convenience: Add by DOI

    /// Look up a DOI via OpenAlex and create the item in Zotero (idempotent).
    /// Returns the created item key and a summary of what was added.
    public func addItemByDOI(
        doi: String,
        collectionKeys: [String] = [],
        tags: [String] = [],
        academicClient: AcademicSearchClient,
        target: LibraryTarget = .user
    ) async throws -> (key: String, summary: String, isDuplicate: Bool) {
        let resolver = DOIResolver(academic: academicClient)
        return try await addItemByDOI(doi: doi, collectionKeys: collectionKeys, tags: tags, resolver: resolver, target: target)
    }

    /// Look up a DOI via the universal DOI resolver and create the item in Zotero (idempotent).
    /// Cascading resolution: OpenAlex → doi.org → Airiti.
    /// Returns isDuplicate=true if an item with the same DOI already exists.
    public func addItemByDOI(
        doi: String,
        collectionKeys: [String] = [],
        tags: [String] = [],
        resolver: DOIResolver,
        target: LibraryTarget = .user
    ) async throws -> (key: String, summary: String, isDuplicate: Bool) {
        // Idempotency check: search by DOI in Zotero Web API
        if let existing = try await searchItemByDOI(doi: doi, target: target) {
            return (key: existing.key, summary: "DOI \(doi) already exists [key: \(existing.key)]", isDuplicate: true)
        }

        let metadata = try await resolver.resolve(doi: doi)
        // A paper can have several DOIs, and the item gets the one that the registry names.
        if DOIIndex.normalized(metadata.doi) != DOIIndex.normalized(doi), let existing = try await searchItemByDOI(doi: metadata.doi, target: target) {
            return (key: existing.key, summary: "DOI \(doi) is registered as \(metadata.doi), which already exists [key: \(existing.key)]", isDuplicate: true)
        }
        let itemData = metadata.toZoteroItemData(collectionKeys: collectionKeys, tags: tags)
        let result = try await createItem(itemData, target: target)

        let authorStr = metadata.creators.prefix(3).map { c in
            if let name = c.name { return name }
            return [c.firstName, c.lastName].compactMap { $0 }.joined(separator: " ")
        }.joined(separator: ", ")
        let etAl = metadata.creators.count > 3 ? " et al." : ""
        let dateStr = metadata.date != nil ? " (\(metadata.date!))" : ""
        let summary = "\(metadata.title) — \(authorStr)\(etAl)\(dateStr) [key: \(result.key)] (via \(metadata.source))"

        return (key: result.key, summary: summary, isDuplicate: false)
    }

    // MARK: - File Upload

    /// Upload a local file as an attachment to a Zotero item.
    /// Implements the full Zotero Web API v3 file upload flow:
    /// 1. Create attachment item  2. Get upload authorization
    /// 3. Upload file to S3       4. Register upload
    public func addAttachment(
        parentItemKey: String,
        filePath: String,
        title: String? = nil,
        target: LibraryTarget = .user
    ) async throws -> (attachmentKey: String, filename: String) {
        let fileURL = URL(fileURLWithPath: filePath)
        let filename = fileURL.lastPathComponent
        let fileData = try Data(contentsOf: fileURL)

        // Detect content type from extension
        let contentType: String
        switch fileURL.pathExtension.lowercased() {
        case "pdf": contentType = "application/pdf"
        case "epub": contentType = "application/epub+zip"
        case "html", "htm": contentType = "text/html"
        case "png": contentType = "image/png"
        case "jpg", "jpeg": contentType = "image/jpeg"
        default: contentType = "application/octet-stream"
        }

        // Step 1: Create attachment item
        let attachmentData: [String: Any] = [
            "itemType": "attachment",
            "parentItem": parentItemKey,
            "linkMode": "imported_file",
            "title": title ?? filename,
            "contentType": contentType,
            "filename": filename,
            "tags": [] as [[String: Any]]
        ]

        let createResult = try await post(path: "\(libraryPath(for: target))/items", body: [attachmentData])

        guard let successful = createResult["successful"] as? [String: Any],
              let first = successful["0"] as? [String: Any],
              let attachmentKey = first["key"] as? String else {
            if let failed = createResult["failed"] as? [String: Any],
               let firstFail = failed["0"] as? [String: Any],
               let message = firstFail["message"] as? String {
                throw ZoteroWebAPIError.writeFailed("Create attachment failed: \(message)")
            }
            throw ZoteroWebAPIError.writeFailed("Unknown error creating attachment item")
        }

        // Step 2: Get upload authorization
        let md5 = fileData.md5Hash
        let filesize = fileData.count
        let mtime = Int(Date().timeIntervalSince1970 * 1000)

        let authURL = URL(string: "\(baseURL)\(libraryPath(for: target))/items/\(attachmentKey)/file")!
        var authRequest = makeRequest(method: "POST", url: authURL)
        authRequest.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        authRequest.setValue("*", forHTTPHeaderField: "If-None-Match")

        let authBody = "md5=\(md5)&filename=\(filename.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? filename)&filesize=\(filesize)&mtime=\(mtime)"
        authRequest.httpBody = authBody.data(using: .utf8)

        let (authData, authResponse) = try await session.data(for: authRequest)

        guard let authHTTP = authResponse as? HTTPURLResponse,
              authHTTP.statusCode == 200 else {
            let code = (authResponse as? HTTPURLResponse)?.statusCode ?? 0
            let body = String(data: authData, encoding: .utf8) ?? ""
            throw ZoteroWebAPIError.httpError(code, "Upload auth failed: \(body)")
        }

        guard let authJSON = try? JSONSerialization.jsonObject(with: authData) as? [String: Any] else {
            throw ZoteroWebAPIError.networkError("Cannot parse upload authorization response")
        }

        // Check if file already exists on server
        if let exists = authJSON["exists"] as? Int, exists == 1 {
            return (attachmentKey: attachmentKey, filename: filename)
        }

        guard let uploadURL = authJSON["url"] as? String,
              let uploadContentType = authJSON["contentType"] as? String,
              let prefix = authJSON["prefix"] as? String,
              let suffix = authJSON["suffix"] as? String,
              let uploadKey = authJSON["uploadKey"] as? String else {
            throw ZoteroWebAPIError.networkError("Incomplete upload authorization response")
        }

        // Step 3: Upload file to S3 (prefix + fileData + suffix)
        guard let uploadEndpoint = URL(string: uploadURL) else {
            throw ZoteroWebAPIError.networkError("Invalid upload URL: \(uploadURL)")
        }

        var uploadRequest = URLRequest(url: uploadEndpoint)
        uploadRequest.httpMethod = "POST"
        uploadRequest.setValue(uploadContentType, forHTTPHeaderField: "Content-Type")

        var body = Data()
        body.append(Data(prefix.utf8))
        body.append(fileData)
        body.append(Data(suffix.utf8))
        uploadRequest.httpBody = body

        let (_, uploadResponse) = try await session.data(for: uploadRequest)

        guard let uploadHTTP = uploadResponse as? HTTPURLResponse,
              uploadHTTP.statusCode == 201 else {
            let code = (uploadResponse as? HTTPURLResponse)?.statusCode ?? 0
            throw ZoteroWebAPIError.httpError(code, "S3 upload failed")
        }

        // Step 4: Register upload
        let registerURL = URL(string: "\(baseURL)\(libraryPath(for: target))/items/\(attachmentKey)/file")!
        var registerRequest = makeRequest(method: "POST", url: registerURL)
        registerRequest.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        registerRequest.setValue("*", forHTTPHeaderField: "If-None-Match")
        registerRequest.httpBody = "upload=\(uploadKey)".data(using: .utf8)

        let (registerData, registerResponse) = try await session.data(for: registerRequest)

        guard let registerHTTP = registerResponse as? HTTPURLResponse,
              registerHTTP.statusCode == 204 else {
            let code = (registerResponse as? HTTPURLResponse)?.statusCode ?? 0
            let body = String(data: registerData, encoding: .utf8) ?? ""
            throw ZoteroWebAPIError.httpError(code, "Register upload failed: \(body)")
        }

        return (attachmentKey: attachmentKey, filename: filename)
    }

    // MARK: - HTTP Helpers

    private func makeRequest(method: String, url: URL) -> URLRequest {
        // A write or a deletion is based on what a read says, so no read takes an older answer from a cache.
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = method
        request.setValue("3", forHTTPHeaderField: "Zotero-API-Version")
        request.setValue(apiKey, forHTTPHeaderField: "Zotero-API-Key")
        return request
    }

    private func post(path: String, body: Any) async throws -> [String: Any] {
        let url = URL(string: "\(baseURL)\(path)")!
        var request = makeRequest(method: "POST", url: url)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        // Idempotency token
        let writeToken = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        request.setValue(writeToken, forHTTPHeaderField: "Zotero-Write-Token")

        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw ZoteroWebAPIError.networkError("Invalid response")
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw ZoteroWebAPIError.httpError(httpResponse.statusCode, body)
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ZoteroWebAPIError.networkError("Cannot parse response")
        }

        return json
    }

    /// The key, when it is one. Anything else, such as `ABCD1234?`, could address another item than the text names.
    private func checked(_ key: String) throws -> String {
        guard key.utf8.count == 8, key.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) }) else {
            throw ZoteroWebAPIError.writeFailed("\"\(key)\" is not a Zotero key (eight capital letters or digits), so nothing was written.")
        }
        return key
    }

    private func patch(path: String, body: [String: Any], version: Int) async throws {
        let url = URL(string: "\(baseURL)\(path)")!
        var request = makeRequest(method: "PATCH", url: url)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("\(version)", forHTTPHeaderField: "If-Unmodified-Since-Version")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw ZoteroWebAPIError.networkError("Invalid response")
        }

        if httpResponse.statusCode == 412 { throw ZoteroWebAPIError.versionConflict }
        guard httpResponse.statusCode == 204 else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw ZoteroWebAPIError.httpError(httpResponse.statusCode, body)
        }
    }

    private func delete(path: String, version: Int) async throws {
        let url = URL(string: "\(baseURL)\(path)")!
        var request = makeRequest(method: "DELETE", url: url)
        request.setValue("\(version)", forHTTPHeaderField: "If-Unmodified-Since-Version")

        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw ZoteroWebAPIError.networkError("Invalid response")
        }

        if httpResponse.statusCode == 412 { throw ZoteroWebAPIError.versionConflict }
        guard httpResponse.statusCode == 204 else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw ZoteroWebAPIError.httpError(httpResponse.statusCode, body)
        }
    }
}

// MARK: - Errors

public enum ZoteroWebAPIError: Error, LocalizedError {
    case missingAPIKey
    case authenticationFailed(String)
    case networkError(String)
    case httpError(Int, String)
    case writeFailed(String)
    case versionConflict

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "ZOTERO_API_KEY environment variable not set. Get your key at https://www.zotero.org/settings/keys/new"
        case .authenticationFailed(let msg):
            return "Zotero authentication failed: \(msg)"
        case .networkError(let msg):
            return "Network error: \(msg)"
        case .httpError(let code, let body):
            return "HTTP \(code): \(body.prefix(200))"
        case .writeFailed(let msg):
            return "Write failed: \(msg)"
        case .versionConflict:
            return "Version conflict — another client changed this item or collection after it was read, so this write was not made. Try again."
        }
    }
}

/// Another client changed this item, or something below it, between two reads of the same operation.
struct ItemChanged: LocalizedError {
    let key: String
    var errorDescription: String? { "Version conflict — another client changed item \(key) in the meantime." }
}

/// Whether something exists already could not be found out, so it was not created.
struct DuplicateCheckFailed: LocalizedError {
    let what: String
    let reason: String
    var errorDescription: String? { "Could not check whether \(what) exists already, so nothing was created. Try again. (\(reason))" }
}

/// The DOIs of the items of each library, as of the version of the library they were read at.
actor DOIIndex {
    private var libraries: [String: (version: Int, dois: [String: Set<String>])] = [:]

    func version(of library: String) -> Int { libraries[library]?.version ?? 0 }

    /// Takes in what changed since the version of the index. Of two checks at the same time the one with the older version may come
    /// last; the index then has all of its changes already.
    func add(_ changed: [(key: String, dois: Set<String>)], to library: String, version: Int) {
        guard version >= self.version(of: library) else { return }
        var dois = libraries[library]?.dois ?? [:]
        for item in changed { dois[item.key] = item.dois }
        libraries[library] = (version, dois.filter { !$0.value.isEmpty })
    }

    func keys(of library: String, with doi: String) -> [String] {
        (libraries[library]?.dois ?? [:]).filter { $0.value.contains(doi) }.keys.sorted()
    }

    static func dois(of item: ZoteroServerItem) -> Set<String> {
        dois(field: item.data["DOI"] as? String, extra: item.data["extra"] as? String)
    }

    /// The DOI field, and the lines of `extra` that start with `DOI:`, which is where Zotero keeps the DOI of a type without the field.
    static func dois(field: String?, extra: String?) -> Set<String> {
        let lines = (extra ?? "").components(separatedBy: .newlines).filter { $0.lowercased().hasPrefix("doi:") }
        return Set((lines + [field ?? ""]).map(normalized).filter { !$0.isEmpty })
    }

    /// A DOI in the form for comparing: without the address or label in front of it, without the percent signs that an address needs
    /// for some characters, and in small letters, because DOIs do not distinguish capital ones. Empty for a text that is not a DOI:
    /// two items with `n/a` in the field are not the same paper. A short DOI, such as `10/abcde`, is one.
    static func normalized(_ doi: String) -> String {
        var text = doi.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for prefix in ["doi:", "https://", "http://", "www.", "dx.", "doi.org/"] where text.hasPrefix(prefix) {
            text = text.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
        }
        text = text.removingPercentEncoding?.lowercased() ?? text
        return text.hasPrefix("10.") || text.hasPrefix("10/") ? text : ""
    }

    static func normalizedTitle(_ title: String) -> String { title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
}

// MARK: - MD5 Hash Helper

extension Data {
    var md5Hash: String {
        var digest = [UInt8](repeating: 0, count: Int(CC_MD5_DIGEST_LENGTH))
        self.withUnsafeBytes { buffer in
            _ = CC_MD5(buffer.baseAddress, CC_LONG(self.count), &digest)
        }
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - AnyCodable helper for generic JSON decoding

struct AnyCodable: Codable {
    let value: Any

    init(_ value: Any) { self.value = value }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let v = try? container.decode(Bool.self) { value = v }
        else if let v = try? container.decode(Int.self) { value = v }
        else if let v = try? container.decode(Double.self) { value = v }
        else if let v = try? container.decode(String.self) { value = v }
        else if container.decodeNil() { value = NSNull() }
        else { value = NSNull() }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch value {
        case let v as Bool: try container.encode(v)
        case let v as Int: try container.encode(v)
        case let v as Double: try container.encode(v)
        case let v as String: try container.encode(v)
        default: try container.encodeNil()
        }
    }
}
