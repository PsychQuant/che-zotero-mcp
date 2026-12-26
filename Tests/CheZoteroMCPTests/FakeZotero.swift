import Foundation
import CheMCPKit
import SQLite3
import XCTest
@testable import CheZoteroMCPCore

/// The Zotero Web API for items and collections, inside the test process: no request leaves it.
/// It follows https://www.zotero.org/support/dev/web_api/v3/write_requests: a list in a PATCH replaces the whole list,
/// and a write that does not carry the current version number gets 412. What the page does not say follows the server's
/// source (https://github.com/zotero/dataserver): deleting an item deletes everything below it, a list of child items
/// leaves out what is in the trash unless the request asks for it, an attachment that can have no annotations gets 400 for it, and it never tells a key without access to notes that
/// there are any. An answer lists every field of the item's type, empty ones too, and a write of a field or a creator
/// type that the item's type does not have gets 400, except that `author` becomes the first creator type of an item type
/// that has no authors. It stores a text without the spaces around it. When an item gets a related item, that one gets
/// the relation too, and the same new version. A quick search (`q`) looks at titles, creators and years, not at DOIs.
///
/// It also stands in for doi.org, which knows every DOI that starts with 10.1000/ and the short DOI 10/short-of-x. Other
/// addresses get 501.
final class FakeZotero: URLProtocol {
    struct Item {
        var version: Int
        var data: [String: Any]
    }

    /// What goes wrong with a request.
    enum Failure {
        case status(Int)
        /// The connection ends without an answer, before or after the server did what was asked.
        case noAnswer(done: Bool)
        /// The answer says that there is one more object than it lists.
        case incompleteList
    }

    private struct Event {
        var request: String
        var remaining: Int
        var failure: Failure?
        var change: (() -> Void)?
    }

    private static let host = "zotero.invalid"
    /// Some of the fields and creator types of some item types. The server has no opinion here about other types.
    private static let types: [String: (fields: Set<String>, creators: [String])] = [
        "journalArticle": (["title", "abstractNote", "publicationTitle", "volume", "issue", "pages", "date", "series", "language",
                            "DOI", "ISSN", "shortTitle", "url", "accessDate", "rights", "extra"],
                           ["author", "contributor", "editor", "translator", "reviewedAuthor"]),
        "conferencePaper": (["title", "abstractNote", "date", "proceedingsTitle", "conferenceName", "place", "publisher", "volume", "pages",
                             "series", "language", "DOI", "ISBN", "shortTitle", "url", "accessDate", "rights", "extra"],
                            ["author", "contributor", "editor", "translator", "seriesEditor"]),
        "presentation": (["title", "abstractNote", "date", "presentationType", "place", "meetingName", "url", "accessDate", "language",
                          "shortTitle", "rights", "extra"],
                         ["presenter", "contributor"]),
    ]
    /// What an item of any type can have.
    private static let common: Set<String> = ["itemType", "creators", "tags", "collections", "relations", "parentItem", "deleted", "inPublications"]
    /// The kinds of files that can have annotations. The server refuses a request for what is below another one, or below a link.
    private static let withAnnotations: Set<String> = ["application/pdf", "application/epub+zip", "text/html"]
    private static let userID = 1
    /// Guards the variables below.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var items: [String: Item] = [:]
    nonisolated(unsafe) private static var collections: [String: Item] = [:]
    nonisolated(unsafe) private static var libraryVersion = 100
    nonisolated(unsafe) private static var writeLog: [String] = []
    nonisolated(unsafe) private static var events: [Event] = []
    nonisolated(unsafe) private static var notesAccess = true
    nonisolated(unsafe) private static var readCount = (fromServer: 0, fromCacheAllowed: 0)

    static func reset(_ data: [String: [String: Any]], collections names: [String: [String: Any]] = [:], keyCanReadNotes: Bool = true) {
        lock.withLock {
            libraryVersion = 100
            items = data.mapValues { Item(version: 100, data: $0) }
            collections = names.mapValues { Item(version: 100, data: $0) }
            writeLog = []
            events = []
            notesAccess = keyCanReadNotes
            readCount = (0, 0)
        }
    }

    /// The fields that an item of this type has, without the creators and what every item can have.
    static func fields(of itemType: String) -> Set<String> { types[itemType]?.fields ?? [] }

    static func item(_ key: String) -> Item? { lock.withLock { items[key] } }
    static var allItems: [String: Item] { lock.withLock { items } }
    static var allCollections: [String: Item] { lock.withLock { collections } }
    static var writes: [String] { lock.withLock { writeLog } }
    /// How many reads asked for an answer of the server only, and how many would have taken one from a cache.
    static var reads: (fromServer: Int, fromCacheAllowed: Int) { lock.withLock { readCount } }

    /// The keys of the items directly below an item.
    static func children(_ key: String) -> Set<String> {
        lock.withLock { Set(items.filter { $0.value.data["parentItem"] as? String == key }.keys) }
    }

    /// Another client changes the item right after the next time it is read.
    static func change(_ key: String, afterReadTo data: [String: Any]) {
        change(key, to: data, after: "GET \(key)")
    }

    /// Another client changes or adds an item, or deletes it (nil), right after the given request, such as `GET ITEM0001/children`.
    static func change(_ key: String, to data: [String: Any]?, after request: String, occurrence: Int = 1) {
        let change = {
            guard let data else { return remove([key]) }
            apply(data, to: key)
        }
        lock.withLock { events.append(Event(request: request, remaining: occurrence, change: change)) }
    }

    /// Something happens on this computer right after the given request.
    static func after(_ request: String, occurrence: Int = 1, run action: @escaping () -> Void) {
        lock.withLock { events.append(Event(request: request, remaining: occurrence, change: action)) }
    }

    static func fail(_ request: String, occurrence: Int = 1, with failure: Failure) {
        lock.withLock { events.append(Event(request: request, remaining: occurrence, failure: failure)) }
    }

    /// A session whose requests all come here.
    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeZotero.self]
        return URLSession(configuration: configuration)
    }

    static func makeAPI() -> ZoteroWebAPI {
        ZoteroWebAPI(apiKey: "test", userId: userID, baseURL: "https://\(host)", session: makeSession())
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let answer = Self.lock.withLock({ Self.serve(request) }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
            return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: answer.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: answer.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    private struct Answer {
        var status: Int
        var headers: [String: String] = [:]
        var body = Data()
    }

    /// Answers a request and lets the events that wait for it happen; nil is a connection that ended without an answer.
    private static func serve(_ request: URLRequest) -> Answer? {
        guard let url = request.url else { return Answer(status: 501) }
        if url.host == "doi.org", url.path.hasPrefix("/10.1000/") || url.path.hasPrefix("/10/short-of-") {
            // Another name of a registered DOI: 10.1000/alias-of-x and the short DOI 10/short-of-x stand for 10.1000/x.
            let doi = String(url.path.dropFirst()).replacingOccurrences(of: "alias-of-", with: "").replacingOccurrences(of: "10/short-of-", with: "10.1000/")
            return json(["type": "article-journal", "title": "Title of \(doi)", "DOI": doi])
        }
        guard url.host == host else { return Answer(status: 501) }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let method = request.httpMethod ?? "GET"
        let parameters = Dictionary(uniqueKeysWithValues: query.map { ($0.name, $0.value ?? "") })
        if method == "GET" {
            if request.cachePolicy == .reloadIgnoringLocalCacheData { readCount.fromServer += 1 } else { readCount.fromCacheAllowed += 1 }
        }

        let library = "/users/\(userID)"
        let path = ["\(library)/items/", "\(library)/collections/"].first(where: url.path.hasPrefix).map { String(url.path.dropFirst($0.count)) }
        let name = "\(method) " + (path ?? parameters["itemKey"] ?? url.path)
        if method != "GET" { writeLog.append(name) }

        var due: [Event] = []
        for index in events.indices where events[index].request == name {
            events[index].remaining -= 1
            if events[index].remaining == 0 { due.append(events[index]) }
        }
        let failure = due.compactMap(\.failure).first
        switch failure {
        case .status(let status): return Answer(status: status)
        case .noAnswer(done: false): return nil
        default: break
        }

        var answer: Answer
        if url.path == "/keys/current", method == "GET" {
            answer = json(["userID": userID, "access": ["user": ["library": true, "files": true, "notes": notesAccess, "write": true]]])
        } else if url.path == "/itemTypeCreatorTypes", method == "GET" {
            answer = types[parameters["itemType"] ?? ""].map { json($0.creators.map { ["creatorType": $0, "localized": $0] }) } ?? Answer(status: 400)
        } else if url.path == "\(library)/items", method == "GET" {
            answer = list(items.filter { isFound($0.value, parameters) }, parameters)
        } else if url.path == "\(library)/items", method == "POST" {
            answer = create(in: &items, request)
        } else if url.path == "\(library)/collections", method == "GET" {
            answer = list(collections, parameters)
        } else if url.path == "\(library)/collections", method == "POST" {
            answer = create(in: &collections, request)
        } else if url.path == "\(library)/items", method == "DELETE" {
            answer = delete(parameters["itemKey"]?.components(separatedBy: ",") ?? [], request)
        } else if let path, path.hasSuffix("/children"), method == "GET" {
            answer = list(childrenOf: String(path.dropLast("/children".count)), parameters)
        } else if let path {
            answer = single(path, method, request)
        } else {
            answer = Answer(status: 501)
        }
        due.forEach { $0.change?() }

        switch failure {
        case .noAnswer: return nil
        case .incompleteList: answer.headers["Total-Results"] = answer.headers["Total-Results"].flatMap(Int.init).map { "\($0 + 1)" }
        default: break
        }
        return answer
    }

    private static func single(_ key: String, _ method: String, _ request: URLRequest) -> Answer {
        guard let item = items[key] else { return Answer(status: 404) }
        if method == "GET" { return json(object(key, item)) }

        guard let sent = request.value(forHTTPHeaderField: "If-Unmodified-Since-Version") else { return Answer(status: 428) }
        guard Int(sent) == item.version else { return Answer(status: 412, body: Data("Item has been modified".utf8)) }
        switch method {
        case "PATCH":
            let change = try! JSONSerialization.jsonObject(with: body(of: request)) as! [String: Any]
            if let parent = change["parentItem"] as? String, items[parent] == nil { return Answer(status: 409) }
            if let refusal = refusal(of: change, for: item.data["itemType"] as? String ?? "") {
                return Answer(status: 400, body: Data(refusal.utf8))
            }
            let old = relatedKeys(item.data["relations"])
            apply(change.mapValues { ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? $0 }, to: key)
            for related in relatedKeys(change["relations"]).subtracting(old) { relate(related, to: key) }
        case "DELETE":
            remove([key])
        default:
            return Answer(status: 405)
        }
        return Answer(status: 204)
    }

    /// The keys of the related items in this library.
    private static func relatedKeys(_ relations: Any?) -> Set<String> {
        let related = (relations as? [String: Any])?["dc:relation"]
        let addresses = related as? [String] ?? (related as? String).map { [$0] } ?? []
        return Set(addresses.filter { $0.hasPrefix(address("")) }.map { String($0.dropFirst(address("").count)) })
    }

    static func address(_ key: String) -> String { "http://zotero.org/users/\(userID)/items/\(key)" }

    /// The other side of a new relation.
    private static func relate(_ related: String, to key: String) {
        guard let keys = items[related].map({ relatedKeys($0.data["relations"]) }) else { return }
        items[related]?.version = libraryVersion
        var relations = items[related]?.data["relations"] as? [String: Any] ?? [:]
        relations["dc:relation"] = keys.union([key]).sorted().map(address)
        items[related]?.data["relations"] = relations
    }

    private static func withEmptyFields(_ data: [String: Any]) -> [String: Any] {
        guard let type = types[data["itemType"] as? String ?? ""] else { return data }
        var all: [String: Any] = Dictionary(uniqueKeysWithValues: type.fields.map { ($0, "") })
        all["creators"] = [String]()
        all["relations"] = [String: String]()
        return all.merging(data) { $1 }
    }

    private static func refusal(of change: [String: Any], for itemType: String) -> String? {
        guard let type = types[itemType] else { return nil }
        if let field = change.keys.sorted().first(where: { !type.fields.contains($0) && !common.contains($0) }) {
            return "'\(field)' is not a valid field for type '\(itemType)'"
        }
        let creators = (change["creators"] as? [[String: Any]] ?? []).compactMap { $0["creatorType"] as? String }
        return creators.first { !type.creators.contains($0) && $0 != "author" }.map { "'\($0)' is not a valid creator type for item type '\(itemType)'" }
    }

    private static func object(_ key: String, _ item: Item) -> [String: Any] {
        ["key": key, "version": item.version, "data": withEmptyFields(item.data)]
    }

    /// Several items in one request: all of them or none, with the version number of the library.
    private static func delete(_ keys: [String], _ request: URLRequest) -> Answer {
        guard (1...50).contains(keys.count) else { return Answer(status: 400) }
        guard let sent = request.value(forHTTPHeaderField: "If-Unmodified-Since-Version") else { return Answer(status: 428) }
        guard Int(sent) == libraryVersion else { return Answer(status: 412, body: Data("Library has been modified".utf8)) }
        remove(keys)
        return Answer(status: 204)
    }

    private static func list(childrenOf key: String, _ parameters: [String: String]) -> Answer {
        guard let item = items[key] else { return Answer(status: 404) }
        if item.data["itemType"] as? String == "attachment",
           item.data["linkMode"] as? String == "linked_url" || !withAnnotations.contains(item.data["contentType"] as? String ?? "") { return Answer(status: 400) }
        return list(items.filter { $0.value.data["parentItem"] as? String == key && isFound($0.value, parameters) }, parameters)
    }

    /// One page of a list in the order of the keys, with the headers that tell how long the whole list is and which version it has.
    private static func list(_ found: [String: Item], _ parameters: [String: String]) -> Answer {
        let all = found.filter { $0.value.version > parameters["since"].flatMap(Int.init) ?? 0 }.sorted { $0.key < $1.key }
        let page = all.dropFirst(parameters["start"].flatMap(Int.init) ?? 0).prefix(min(parameters["limit"].flatMap(Int.init) ?? 25, 100))
        var answer = json(page.map { object($0.key, $0.value) })
        answer.headers = ["Total-Results": "\(all.count)", "Last-Modified-Version": "\(libraryVersion)"]
        return answer
    }

    private static func isFound(_ item: Item, _ parameters: [String: String]) -> Bool {
        let type = item.data["itemType"] as? String ?? ""
        if parameters["includeTrashed"] != "1", item.data["deleted"] != nil { return false }
        if !notesAccess, type == "note" { return false }
        if let types = parameters["itemType"], types.hasPrefix("-"), types.dropFirst().components(separatedBy: " || ").contains(type) { return false }
        guard let words = parameters["q"] else { return true }
        return (item.data["title"] as? String ?? "").localizedCaseInsensitiveContains(words)
    }

    private static func create(in objects: inout [String: Item], _ request: URLRequest) -> Answer {
        libraryVersion += 1
        var created: [String: Any] = [:]
        for (index, data) in (try! JSONSerialization.jsonObject(with: body(of: request)) as! [[String: Any]]).enumerated() {
            let key = String(format: "NEW%05d", libraryVersion * 50 + index)
            objects[key] = Item(version: libraryVersion, data: data)
            created["\(index)"] = object(key, Item(version: libraryVersion, data: data))
        }
        return json(["successful": created, "success": [:], "unchanged": [:], "failed": [:]] as [String: Any])
    }

    private static func json(_ object: Any) -> Answer {
        Answer(status: 200, body: try! JSONSerialization.data(withJSONObject: object))
    }

    private static func apply(_ change: [String: Any], to key: String) {
        libraryVersion += 1
        items[key, default: Item(version: 0, data: [:])].version = libraryVersion
        items[key]?.data.merge(change) { _, new in new }
        if let creators = change["creators"] as? [[String: Any]], let type = types[items[key]?.data["itemType"] as? String ?? ""], !type.creators.contains("author") {
            items[key]?.data["creators"] = creators.map { $0["creatorType"] as? String == "author" ? $0.merging(["creatorType": type.creators[0]]) { $1 } : $0 }
        }
        // An item that gets another type loses the fields that this type does not have.
        if let type = (change["itemType"] as? String).flatMap({ types[$0] }) {
            let data = items[key]?.data ?? [:]
            items[key]?.data = data.filter { type.fields.contains($0.key) || common.contains($0.key) }
        }
    }

    private static func remove(_ keys: [String]) {
        libraryVersion += 1
        var next = keys
        while let key = next.popLast() {
            items[key] = nil
            next += items.filter { $0.value.data["parentItem"] as? String == key }.keys
        }
    }

    /// URLSession hands the body to a URLProtocol as a stream.
    private static func body(of request: URLRequest) -> Data {
        if let data = request.httpBody { return data }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(buffer, count: count) }
        return data
    }
}

/// A server on a temporary folder: a small Zotero database, and nothing of the home folder.
struct TestServer {
    struct LocalItem {
        var key: String
        var fields: [String: String]
        var tags: [String] = []
        var collections: [String] = []
        /// Notes below the item; `synced` is false for one that Zotero has not sent to the server yet.
        var notes: [(key: String, synced: Bool)] = []
    }

    let folder: URL
    let server: CheZoteroMCPServer

    init(local: [LocalItem]) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("che-zotero-mcp-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Self.makeDatabase(at: folder.appendingPathComponent("zotero.sqlite").path, items: local)
        try await self.init(folder: folder) { EmbeddingManager(storagePath: $0) }
        try setProfiles([Self.settings(dataFolder: folder.path)])
    }

    /// The server as it is after a restart: the same files, and nothing else of the one before.
    func restarted(embeddings: (String) -> EmbeddingManager = { EmbeddingManager(storagePath: $0) }) async throws -> TestServer {
        try await TestServer(folder: folder, embeddings: embeddings)
    }

    private init(folder: URL, embeddings: (String) -> EmbeddingManager) async throws {
        self.folder = folder
        server = await CheZoteroMCPServer(
            reader: try ZoteroReader(dbPath: folder.appendingPathComponent("zotero.sqlite").path),
            zoteroProfiles: ZoteroProfiles(folder: folder.appendingPathComponent("Zotero settings")),
            embeddings: embeddings(folder.appendingPathComponent("embeddings.sqlite").path),
            config: try ConfigManager(configDir: folder.path),
            graphEngine: GraphEngine(),
            webAPI: FakeZotero.makeAPI(),
            otherSites: FakeZotero.makeSession()
        )
    }

    /// Writes the profiles of the Zotero app, each one with the text of its `prefs.js`, or nil when it was never started.
    func setProfiles(_ settings: [String?]) throws {
        let app = folder.appendingPathComponent("Zotero settings")
        try? FileManager.default.removeItem(at: app)
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        var list = "[General]\nStartWithLastProfile=1\n"
        for (index, text) in settings.enumerated() {
            let path = "Profiles/\(index).test"
            try FileManager.default.createDirectory(at: app.appendingPathComponent(path), withIntermediateDirectories: true)
            try text?.write(to: app.appendingPathComponent("\(path)/prefs.js"), atomically: true, encoding: .utf8)
            list += "\n[Profile\(index)]\nName=\(index)\nIsRelative=1\nPath=\(path)\n"
        }
        try list.write(to: app.appendingPathComponent("profiles.ini"), atomically: true, encoding: .utf8)
    }

    /// The settings that Zotero writes for a data folder.
    static func settings(dataFolder: String) -> String {
        let path = dataFolder.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return """
            // Mozilla User Preferences

            user_pref("extensions.zotero.dataDir", "\(path)");
            user_pref("extensions.zotero.sync.server.username", "test");
            user_pref("extensions.zotero.useDataDir", true);

            """
    }

    /// Makes another data folder with a database, and returns its path.
    func addDataFolder(_ name: String, local: [LocalItem]) throws -> String {
        let path = folder.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        try Self.makeDatabase(at: path.appendingPathComponent("zotero.sqlite").path, items: local)
        return path.path
    }

    /// A change that a person makes in the Zotero app.
    func changeLocally(_ sql: String) {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        XCTAssertEqual(sqlite3_open(folder.appendingPathComponent("zotero.sqlite").path, &db), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK, String(cString: sqlite3_errmsg(db)))
    }

    func remove() { try? FileManager.default.removeItem(at: folder) }

    /// The text of the tool's answer, and whether it is an error.
    func call(_ tool: String, _ arguments: [String: Value]) async throws -> (text: String, isError: Bool) {
        let result = try await server.handleToolCall(.init(name: tool, arguments: arguments))
        let text = result.content.compactMap { content -> String? in
            if case .text(let text, _, _) = content { return text }
            return nil
        }
        return (text.joined(separator: "\n"), result.isError ?? false)
    }

    /// The tables and columns that ZoteroReader reads.
    private static func makeDatabase(at path: String, items: [LocalItem]) throws {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open(path, &db) == SQLITE_OK else { throw ZoteroError.cannotOpenDatabase(path) }
        func run(_ sql: String) throws {
            guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw ZoteroError.queryFailed(String(cString: sqlite3_errmsg(db))) }
        }
        try run("""
            CREATE TABLE itemTypes (itemTypeID INTEGER PRIMARY KEY, typeName TEXT);
            INSERT INTO itemTypes VALUES (22, 'journalArticle');
            CREATE TABLE libraries (libraryID INTEGER PRIMARY KEY, type TEXT);
            INSERT INTO libraries VALUES (1, 'user'), (2, 'group');
            CREATE TABLE groups (groupID INTEGER PRIMARY KEY, libraryID INT, name TEXT);
            INSERT INTO groups VALUES (77, 2, 'Lab');
            CREATE TABLE items (itemID INTEGER PRIMARY KEY, itemTypeID INT, libraryID INT, key TEXT, dateAdded TEXT, dateModified TEXT, synced INT DEFAULT 0);
            CREATE TABLE deletedItems (itemID INTEGER PRIMARY KEY, dateDeleted TEXT);
            CREATE TABLE itemAttachments (itemID INTEGER PRIMARY KEY, parentItemID INT);
            CREATE TABLE itemNotes (itemID INTEGER PRIMARY KEY, parentItemID INT);
            CREATE TABLE fields (fieldID INTEGER PRIMARY KEY, fieldName TEXT UNIQUE);
            CREATE TABLE itemDataValues (valueID INTEGER PRIMARY KEY, value TEXT);
            CREATE TABLE itemData (itemID INT, fieldID INT, valueID INT);
            CREATE TABLE creators (creatorID INTEGER PRIMARY KEY, firstName TEXT, lastName TEXT);
            CREATE TABLE creatorTypes (creatorTypeID INTEGER PRIMARY KEY, creatorType TEXT);
            CREATE TABLE itemCreators (itemID INT, creatorID INT, creatorTypeID INT, orderIndex INT);
            CREATE TABLE tags (tagID INTEGER PRIMARY KEY, name TEXT UNIQUE);
            CREATE TABLE itemTags (itemID INT, tagID INT);
            CREATE TABLE collections (collectionID INTEGER PRIMARY KEY, collectionName TEXT, key TEXT UNIQUE);
            CREATE TABLE collectionItems (collectionID INT, itemID INT);
            CREATE TABLE syncObjectTypes (syncObjectTypeID INTEGER PRIMARY KEY, name TEXT);
            INSERT INTO syncObjectTypes VALUES (1, 'collection'), (3, 'item');
            CREATE TABLE syncDeleteLog (syncObjectTypeID INT, libraryID INT, key TEXT, dateDeleted TEXT);
            """)
        var childID = 1000
        for (index, item) in items.enumerated() {
            let id = index + 1
            try run("INSERT INTO items VALUES (\(id), 22, 1, '\(item.key)', '2024-01-01', '2024-01-01', 1)")
            for note in item.notes {
                childID += 1
                try run("""
                    INSERT INTO items VALUES (\(childID), 1, 1, '\(note.key)', '2024-01-01', '2024-01-01', \(note.synced ? 1 : 0));
                    INSERT INTO itemNotes VALUES (\(childID), \(id));
                    """)
            }
            for (field, value) in item.fields {
                try run("""
                    INSERT OR IGNORE INTO fields (fieldName) VALUES ('\(field)');
                    INSERT INTO itemDataValues (value) VALUES ('\(value)');
                    INSERT INTO itemData VALUES (\(id), (SELECT fieldID FROM fields WHERE fieldName = '\(field)'), last_insert_rowid());
                    """)
            }
            for tag in item.tags {
                try run("INSERT OR IGNORE INTO tags (name) VALUES ('\(tag)'); INSERT INTO itemTags VALUES (\(id), (SELECT tagID FROM tags WHERE name = '\(tag)'))")
            }
            for collection in item.collections {
                try run("""
                    INSERT OR IGNORE INTO collections (collectionName, key) VALUES ('\(collection)', '\(collection)');
                    INSERT INTO collectionItems VALUES ((SELECT collectionID FROM collections WHERE key = '\(collection)'), \(id));
                    """)
            }
        }
    }
}
