import Foundation
import MCP
import SQLite3
import XCTest
@testable import CheZoteroMCPCore

/// The Zotero Web API for items and collections, inside the test process: no request leaves it.
/// It follows https://www.zotero.org/support/dev/web_api/v3/write_requests: a list in a PATCH replaces the whole list,
/// and a write that does not carry the item's current version number gets 412.
final class FakeZotero: URLProtocol {
    struct Item {
        var version: Int
        var data: [String: Any]
    }

    private static let host = "zotero.invalid"
    private static let userID = 1
    private static let lock = NSLock()
    private static var items: [String: Item] = [:]
    private static var lastVersion = 100
    private static var writeLog: [String] = []
    private static var changeAfterRead: [String: [String: Any]] = [:]

    static func reset(_ data: [String: [String: Any]]) {
        lock.withLock {
            lastVersion = 100
            items = data.mapValues { Item(version: 100, data: $0) }
            writeLog = []
            changeAfterRead = [:]
        }
    }

    static func item(_ key: String) -> Item? { lock.withLock { items[key] } }
    static var writes: [String] { lock.withLock { writeLog } }

    /// Another client changes the item right after the next time it is read.
    static func change(_ key: String, afterReadTo data: [String: Any]) {
        lock.withLock { changeAfterRead[key] = data }
    }

    static func makeAPI() -> ZoteroWebAPI {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeZotero.self]
        return ZoteroWebAPI(apiKey: "test", userId: userID, baseURL: "https://\(host)", session: URLSession(configuration: configuration))
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let (status, body) = Self.lock.withLock { Self.answer(request) }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    private static func answer(_ request: URLRequest) -> (Int, Data) {
        guard let url = request.url, url.host == host,
              let prefix = ["items", "collections"].map({ "/users/\(userID)/\($0)/" }).first(where: url.path.hasPrefix) else { return (501, Data()) }
        let key = String(url.path.dropFirst(prefix.count))
        let method = request.httpMethod ?? "GET"
        if method != "GET" { writeLog.append("\(method) \(key)") }
        guard let item = items[key] else { return (404, Data()) }

        if method == "GET" {
            let body = try! JSONSerialization.data(withJSONObject: ["key": key, "version": item.version, "data": item.data])
            if let change = changeAfterRead.removeValue(forKey: key) { apply(change, to: key) }
            return (200, body)
        }

        guard let sent = request.value(forHTTPHeaderField: "If-Unmodified-Since-Version") else { return (428, Data()) }
        guard Int(sent) == item.version else { return (412, Data("Item has been modified".utf8)) }
        switch method {
        case "PATCH":
            apply(try! JSONSerialization.jsonObject(with: body(of: request)) as! [String: Any], to: key)
        case "DELETE":
            items[key] = nil
        default:
            return (405, Data())
        }
        return (204, Data())
    }

    private static func apply(_ change: [String: Any], to key: String) {
        lastVersion += 1
        items[key]?.version = lastVersion
        items[key]?.data.merge(change) { _, new in new }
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
    }

    let folder: URL
    let server: CheZoteroMCPServer

    init(local: [LocalItem]) async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("che-zotero-mcp-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let database = folder.appendingPathComponent("zotero.sqlite").path
        try Self.makeDatabase(at: database, items: local)
        server = await CheZoteroMCPServer(
            reader: try ZoteroReader(dbPath: database),
            embeddings: EmbeddingManager(storagePath: folder.appendingPathComponent("embeddings.sqlite").path),
            config: try ConfigManager(configDir: folder.path),
            graphEngine: GraphEngine(),
            webAPI: FakeZotero.makeAPI()
        )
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
            CREATE TABLE items (itemID INTEGER PRIMARY KEY, itemTypeID INT, libraryID INT, key TEXT, dateAdded TEXT, dateModified TEXT);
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
            """)
        for (index, item) in items.enumerated() {
            let id = index + 1
            try run("INSERT INTO items VALUES (\(id), 22, 1, '\(item.key)', '2024-01-01', '2024-01-01')")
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
