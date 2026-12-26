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
        let exact = EmbeddingManager.modelInput([0] + Array(10..<8200) + [2])
        let long = EmbeddingManager.modelInput([0] + Array(10..<8201) + [2])

        for input in [exact, long] {
            XCTAssertEqual(input.tokens, [0] + Array(10..<8200) + [2])
            XCTAssertEqual(input.positions.first, 2)
            XCTAssertEqual(input.positions.last, 8193)
            XCTAssertEqual(input.positions.count, 8192)
        }
    }

    // spectra-scenario: semantic-search / The index was built with another model / index of version 1.18.0
    func testIndexOfAnotherModel() async throws {
        let test = try await TestServer(local: [.init(key: "OLDITEM1", fields: ["title": "Growth of tomato plants"])])
        defer { test.remove() }
        let path = test.folder.appendingPathComponent("embeddings.sqlite").path
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(path, &db), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(db, """
            CREATE TABLE embeddings (item_key TEXT PRIMARY KEY, vector BLOB NOT NULL, model_id TEXT NOT NULL);
            INSERT INTO embeddings VALUES ('OLDITEM1', x'0000803F00000000', 'BAAI/bge-m3');
            """, nil, nil, nil), SQLITE_OK)
        sqlite3_close(db)

        let found = try await test.restarted().call("zotero_semantic_search", ["query": "tomato"])
        XCTAssertTrue(found.isError)
        XCTAssertEqual(found.text, "The semantic search index was built with another model, BAAI/bge-m3, and cannot be used with mlx-community/bge-m3-mlx-fp16. Run zotero_build_index to build it again.")

        let manager = EmbeddingManager(storagePath: path)
        XCTAssertEqual(manager.indexCount, 0)

        manager.addToIndex(itemKey: "NEWITEM1", embedding: [0, 1])
        manager.saveToDisk()
        let reopened = EmbeddingManager(storagePath: path)
        XCTAssertEqual(reopened.indexCount, 1)
        XCTAssertTrue(reopened.hasEmbedding(for: "NEWITEM1"))
        XCTAssertNil(manager.modelOfUnusableIndex)
        XCTAssertNil(reopened.modelOfUnusableIndex)
    }

    // spectra-scenario: semantic-search / The model is needed / several ask at once
    func testTheModelIsLoadedOnceForSeveral() async throws {
        let model = LoadedOnce<Int>(), loads = Counter()
        @Sendable func ask() async -> Result<Int, Error> {
            do {
                return .success(try await model.value {
                    let number = await loads.next()
                    try await Task.sleep(nanoseconds: 50_000_000)
                    if number == 1 { throw URLError(.timedOut) }
                    return number
                })
            } catch { return .failure(error) }
        }
        @Sendable func askTogether() async -> [Int?] {
            await withTaskGroup(of: Int?.self) { group in
                for _ in 1...5 { group.addTask { try? await ask().get() } }
                return await group.reduce(into: []) { $0.append($1) }
            }
        }

        let first = await askTogether(), second = await askTogether(), third = await askTogether()

        XCTAssertEqual(first, [nil, nil, nil, nil, nil], "one load that fails, for all five")
        XCTAssertEqual(second, [2, 2, 2, 2, 2], "the next ones try again, with one load")
        XCTAssertEqual(third, [2, 2, 2, 2, 2], "it stays loaded")
    }

    // spectra-scenario: semantic-search / The model is needed / it cannot be loaded
    func testTheModelCannotBeLoaded() async throws {
        let first = try await TestServer(local: [.init(key: "TOMATO01", fields: ["title": "Growth of tomato plants"])])
        defer { first.remove() }
        let index = EmbeddingManager(storagePath: first.folder.appendingPathComponent("embeddings.sqlite").path)
        index.addToIndex(itemKey: "TOMATO01", embedding: [0, 1])
        index.saveToDisk()
        let loads = Counter()
        let test = try await first.restarted { path in
            EmbeddingManager(storagePath: path) { _ in
                _ = await loads.next()
                throw URLError(.cannotFindHost, userInfo: [NSLocalizedDescriptionKey: "huggingface.co was not found"])
            }
        }
        let before = await loads.count
        XCTAssertEqual(before, 0, "nothing is loaded when the server starts")

        for (count, tool) in ["zotero_semantic_search", "zotero_semantic_search", "zotero_build_index"].enumerated() {
            let answer = try await test.call(tool, ["query": "tomato"])
            XCTAssertTrue(answer.isError)
            XCTAssertEqual(answer.text, """
                Error: The model for semantic search, mlx-community/bge-m3-mlx-fp16, could not be loaded: huggingface.co was not found
                The next zotero_semantic_search or zotero_build_index tries again. The other tools work without it.
                """)
            let loaded = await loads.count
            XCTAssertEqual(loaded, count + 1, "each call tries again")
            let other = try await test.call("zotero_search", ["query": "tomato"])
            XCTAssertTrue(!other.isError && other.text.contains("TOMATO01"), other.text)
        }
        let withoutFile = try await first.restarted { path in
            EmbeddingManager(storagePath: path) { _ in
                throw URLError(.unknown, userInfo: [NSLocalizedDescriptionKey: "MLX Error: Failed to load the default metallib. library not found at memory.cpp:69"])
            }
        }
        let answer = try await withoutFile.call("zotero_semantic_search", ["query": "tomato"])
        XCTAssertTrue(answer.text.contains("could not be loaded: MLX cannot use its GPU code. The file mlx.metallib of the release belongs in the folder of CheZoteroMCP.\n"), answer.text)
        XCTAssertEqual(EmbeddingManager(storagePath: first.folder.appendingPathComponent("embeddings.sqlite").path).indexCount, 1, "the index is as it was")
    }

    // spectra-scenario: semantic-search / The model is needed / search after a restart
    func testSearchAfterARestart() async throws {
        try skipWithoutModel()
        let first = try await TestServer(local: [
            .init(key: "TOMATO01", fields: ["title": "Growth of tomato plants under drought stress"]),
            .init(key: "BAYES001", fields: ["title": "Bayesian estimation of item response models"]),
        ])
        defer { first.remove() }
        let built = try await first.call("zotero_build_index", [:])
        XCTAssertFalse(built.isError, built.text)

        let loads = Counter()
        let test = try await first.restarted { path in
            EmbeddingManager(storagePath: path) { progress in
                if await loads.next() == 1 { throw URLError(.timedOut) }
                return try await EmbeddingManager.loadFromHuggingFace(progress)
            }
        }
        let failed = try await test.call("zotero_semantic_search", ["query": "statistics of test items"])
        XCTAssertTrue(failed.isError)

        async let one = test.call("zotero_semantic_search", ["query": "statistics of test items", "limit": .int(1)])
        async let two = test.call("zotero_semantic_search", ["query": "vegetables without water", "limit": .int(1)])
        let (statistics, vegetables) = try await (one, two)
        XCTAssertTrue(!statistics.isError && statistics.text.contains("BAYES001"), statistics.text)
        XCTAssertTrue(!vegetables.isError && vegetables.text.contains("TOMATO01"), vegetables.text)
        let loaded = await loads.count
        XCTAssertEqual(loaded, 2, "one load that failed, and one for both searches")
    }

    // spectra-scenario: semantic-search / A text becomes a vector / similarities that the authors of the model give
    func testSimilaritiesThatTheAuthorsGive() async throws {
        try skipWithoutModel()
        let manager = EmbeddingManager(storagePath: folder.appendingPathComponent("embeddings.sqlite").path)
        let questions = try await manager.embed(texts: ["What is BGE M3?", "Defination of BM25"])
        let answers = try await manager.embed(texts: [
            "BGE M3 is an embedding model supporting dense retrieval, lexical matching and multi-vector interaction.",
            "BM25 is a bag-of-words retrieval function that ranks a set of documents based on the query terms appearing in each document",
        ])

        for (row, expected) in zip(questions, [[0.6265, 0.3477], [0.3499, 0.6780]] as [[Float]]) {
            for (answer, value) in zip(answers, expected) { XCTAssertEqual(dot(row, answer), value, accuracy: 0.002) }
        }
        for vector in questions + answers { XCTAssertEqual(dot(vector, vector), 1, accuracy: 0.00001) }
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

    // spectra-scenario: concurrent-calls / Several calls come at once / reading, writing and storing
    func testReadingWritingAndStoringAtOnce() {
        let path = folder.appendingPathComponent("embeddings.sqlite").path
        let manager = EmbeddingManager(storagePath: path)

        DispatchQueue.concurrentPerform(iterations: 4000) { number in
            manager.addToIndex(itemKey: "ITEM\(number)", embedding: [0, Float(number)])
            _ = manager.cosineSimilarity(keyA: "ITEM\(number)", keyB: "ITEM\(number / 2)")
            _ = manager.modelOfUnusableIndex
            if number % 400 == 0 { manager.saveToDisk() }
        }
        XCTAssertEqual(manager.indexCount, 4000)
        DispatchQueue.concurrentPerform(iterations: 4) { _ in manager.saveToDisk() }

        XCTAssertEqual(EmbeddingManager(storagePath: path).indexCount, 4000)
    }

    // spectra-scenario: concurrent-calls / Several calls come at once / reading the library
    func testReadingTheLibraryAtOnce() async throws {
        let test = try await TestServer(local: (1...30).map { .init(key: "PAPER\(100 + $0)", fields: ["title": "Tomato plants, part \($0)"]) })
        defer { test.remove() }

        try await withThrowingTaskGroup(of: (text: String, isError: Bool).self) { group in
            for number in 1...200 {
                group.addTask {
                    try await number % 2 == 0 ? test.call("zotero_search", ["query": "tomato", "limit": .int(30)]) : test.call("zotero_get_recent", ["limit": .int(30)])
                }
            }
            for try await answer in group { XCTAssertTrue(!answer.isError && answer.text.contains("PAPER130"), answer.text) }
        }
    }

    // spectra-scenario: concurrent-calls / Several calls come at once / while the model is loading
    func testOtherToolsWhileTheModelIsLoading() async throws {
        let first = try await TestServer(local: [.init(key: "TOMATO01", fields: ["title": "Growth of tomato plants"])])
        defer { first.remove() }
        let index = EmbeddingManager(storagePath: first.folder.appendingPathComponent("embeddings.sqlite").path)
        index.addToIndex(itemKey: "TOMATO01", embedding: [0, 1])
        index.saveToDisk()
        let (started, hasStarted) = AsyncStream<Void>.makeStream(), (rest, goOn) = AsyncStream<Void>.makeStream()
        let test = try await first.restarted { path in
            EmbeddingManager(storagePath: path) { _ in
                hasStarted.finish()
                for await _ in rest {}
                throw URLError(.timedOut)
            }
        }
        let timeout = Task { try await Task.sleep(nanoseconds: 20_000_000_000); XCTFail("a tool waits for the model"); goOn.finish() }

        async let search = test.call("zotero_semantic_search", ["query": "tomato"])
        for await _ in started {}
        let found = try await test.call("zotero_search", ["query": "tomato"])
        let similarity = test.server.embeddings.cosineSimilarity(keyA: "TOMATO01", keyB: "TOMATO01")
        timeout.cancel()
        goOn.finish()

        XCTAssertTrue(!found.isError && found.text.contains("TOMATO01"), found.text)
        XCTAssertEqual(similarity, 1)
        let failed = try await search
        XCTAssertTrue(failed.isError)
    }

    // spectra-scenario: concurrent-calls / Several calls come at once / two builds and a search
    func testTwoBuildsAndSearchesAtOnce() async throws {
        try skipWithoutModel()
        let test = try await TestServer(local: (1...40).map { .init(key: "PAPER\(100 + $0)", fields: ["title": "Tomato plants, part \($0)"]) })
        defer { test.remove() }
        let first = try await test.call("zotero_build_index", [:])
        XCTAssertFalse(first.isError, first.text)

        async let one = test.call("zotero_build_index", [:])
        async let two = test.call("zotero_build_index", [:])
        for _ in 1...20 {
            let found = try await test.call("zotero_semantic_search", ["query": "vegetables", "limit": .int(40)])
            XCTAssertTrue(found.text.contains("(40 matches)"), found.text)
        }
        for built in try await [one, two] { XCTAssertTrue(!built.isError && built.text.contains("40 items"), built.text) }

        let after = try await test.restarted().call("zotero_semantic_search", ["query": "vegetables", "limit": .int(100)])
        XCTAssertTrue(after.text.contains("(40 matches)"), after.text)
    }

    // spectra-scenario: semantic-search / The model is needed / without mlx.metallib
    func testMLXWithoutItsGPUCode() throws {
        // MLX finds the file beside the test program, or in the bundle that a build with shaders makes.
        let programs = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
        let files = FileManager.default.enumerator(at: programs, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        try XCTSkipIf(files.contains { $0.pathExtension == "metallib" }, "this build has the GPU code of MLX")

        for _ in 1...2 {
            XCTAssertThrowsError(try EmbeddingManager.limitMemory()) { XCTAssertTrue($0.localizedDescription.contains("metallib"), $0.localizedDescription) }
        }
    }

    // spectra-scenario: semantic-search / The index is built / texts of many lengths
    func testMemoryForTextsOfManyLengths() async throws {
        try skipWithoutModel()
        let test = try await TestServer(local: (1...60).map {
            .init(key: "LENGTH\(10 + $0)", fields: ["title": "Item \($0)", "abstractNote": String(repeating: "budget ", count: $0 * 9)])
        })
        defer { test.remove() }
        let before = memoryOfThisProgram()

        let built = try await test.call("zotero_build_index", [:])

        XCTAssertFalse(built.isError, built.text)
        XCTAssertLessThan(memoryOfThisProgram(), before + 2_000_000_000)
    }

    /// What Activity Monitor shows as the memory of a program, with what the GPU uses.
    private func memoryOfThisProgram() -> UInt64 {
        var info = task_vm_info_data_t()
        let words = MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(words)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: words) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        XCTAssertEqual(result, KERN_SUCCESS)
        return info.phys_footprint
    }

    private actor Counter {
        private(set) var count = 0
        func next() -> Int {
            count += 1
            return count
        }
    }

    private func skipWithoutModel() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CHE_ZOTERO_MODEL_TESTS"] == "1", "set CHE_ZOTERO_MODEL_TESTS=1 to load the model")
    }

    private func dot(_ a: [Float], _ b: [Float]) -> Float { zip(a, b).reduce(0) { $0 + $1.0 * $1.1 } }
}
