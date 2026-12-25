import SQLite3
import XCTest
@testable import CheZoteroMCPCore

/// The embedding model of semantic search (issue #35). The tests that load the model download 1.2 GB and use the GPU, so
/// they run only with `CHE_ZOTERO_MODEL_TESTS=1`; MLX then needs `mlx.metallib` beside the test program.
final class SemanticSearchTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("che-zotero-mcp-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    // spectra-scenario: semantic-search / A text becomes a vector / positions of a short text
    func testPositionsOfAShortText() {
        let input = EmbeddingManager.modelInput([0, 4865, 83, 2])

        XCTAssertEqual(input.tokens, [0, 4865, 83, 2])
        XCTAssertEqual(input.positions, [2, 3, 4, 5])
    }

    // spectra-scenario: semantic-search / A text becomes a vector / text that is longer than the model reads
    func testTextThatIsLongerThanTheModelReads() {
        let exact = EmbeddingManager.modelInput([0] + Array(repeating: 7, count: 8190) + [2])
        let long = EmbeddingManager.modelInput([0] + Array(repeating: 7, count: 8191) + [2])

        for input in [exact, long] {
            XCTAssertEqual(input.tokens, [0] + Array(repeating: 7, count: 8190) + [2])
            XCTAssertEqual(input.positions.first, 2)
            XCTAssertEqual(input.positions.last, 8193)
            XCTAssertEqual(input.positions.count, 8192)
        }
    }

    // spectra-scenario: semantic-search / The index was built with another model / index of version 1.18.0
    func testIndexOfAnotherModel() throws {
        let path = folder.appendingPathComponent("embeddings.sqlite").path
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(path, &db), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(db, """
            CREATE TABLE embeddings (item_key TEXT PRIMARY KEY, vector BLOB NOT NULL, model_id TEXT NOT NULL);
            INSERT INTO embeddings VALUES ('OLDITEM1', x'0000803F00000000', 'BAAI/bge-m3');
            """, nil, nil, nil), SQLITE_OK)
        sqlite3_close(db)

        let manager = EmbeddingManager(storagePath: path)
        XCTAssertEqual(manager.indexCount, 0)

        manager.addToIndex(itemKey: "NEWITEM1", embedding: [0, 1])
        manager.saveToDisk()
        let reopened = EmbeddingManager(storagePath: path)
        XCTAssertEqual(reopened.indexCount, 1)
        XCTAssertTrue(reopened.hasEmbedding(for: "NEWITEM1"))
    }

    // spectra-scenario: semantic-search / A text becomes a vector / similarities that the authors of the model give
    func testSimilaritiesThatTheAuthorsGive() async throws {
        try skipWithoutModel()
        let manager = EmbeddingManager(storagePath: folder.appendingPathComponent("embeddings.sqlite").path)
        try await manager.loadModel()
        let questions = try await manager.embed(texts: ["What is BGE M3?", "Defination of BM25"])
        let answers = try await manager.embed(texts: [
            "BGE M3 is an embedding model supporting dense retrieval, lexical matching and multi-vector interaction.",
            "BM25 is a bag-of-words retrieval function that ranks a set of documents based on the query terms appearing in each document",
        ])

        for (row, expected) in zip(questions, [[0.6265, 0.3477], [0.3499, 0.6780]] as [[Float]]) {
            for (answer, value) in zip(answers, expected) { XCTAssertEqual(dot(row, answer), value, accuracy: 0.002) }
            XCTAssertEqual(dot(row, row), 1, accuracy: 0.00001)
        }
    }

    // spectra-scenario: semantic-search / A person asks for papers by meaning / index and search in two languages
    func testIndexAndSearchInTwoLanguages() async throws {
        try skipWithoutModel()
        let test = try await TestServer(local: [
            .init(key: "TOMATO01", fields: ["title": "Growth of tomato plants under drought stress"]),
            .init(key: "BAYES001", fields: ["title": "Bayesian estimation of item response models"]),
            .init(key: "LONG0001", fields: ["title": "Minutes of a meeting", "abstractNote": String(repeating: "budget ", count: 9000)]),
        ])
        defer { test.remove() }

        let built = try await test.call("zotero_build_index", [:])
        XCTAssertFalse(built.isError, built.text)
        XCTAssertTrue(built.text.contains("3 items"), built.text)

        for query in ["statistics of test items", "項目反應理論的貝氏估計"] {
            let found = try await test.call("zotero_semantic_search", ["query": .string(query), "limit": .int(1)])
            XCTAssertFalse(found.isError, found.text)
            XCTAssertTrue(found.text.contains("BAYES001"), found.text)
        }
    }

    private func skipWithoutModel() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CHE_ZOTERO_MODEL_TESTS"] == "1", "set CHE_ZOTERO_MODEL_TESTS=1 to load the model")
    }

    private func dot(_ a: [Float], _ b: [Float]) -> Float { zip(a, b).reduce(0) { $0 + $1.0 * $1.1 } }
}
