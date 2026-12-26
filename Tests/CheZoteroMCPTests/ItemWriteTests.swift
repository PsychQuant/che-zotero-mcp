import CheMCPKit
import XCTest
@testable import CheZoteroMCPCore

/// Writes to an item that exists, while the local database is behind the server or another client writes too (issue #5).
final class ItemWriteTests: XCTestCase {
    private var test: TestServer!

    override func tearDown() {
        test?.remove()
        super.tearDown()
    }

    private func collections(_ key: String) -> Set<String> {
        Set(FakeZotero.item(key)?.data["collections"] as? [String] ?? [])
    }

    /// Tag name → type; 0 is a tag that a person added.
    private func tags(_ key: String) -> [String: Int] {
        let tags = FakeZotero.item(key)?.data["tags"] as? [[String: Any]] ?? []
        return Dictionary(uniqueKeysWithValues: tags.map { ($0["tag"] as! String, $0["type"] as? Int ?? 0) })
    }

    // MARK: - zotero_add_to_collection

    // spectra-scenario: web-api-item-writes / The local database is behind / unsynced collection is kept
    func testAddToCollectionKeepsCollectionsThatAreNotSyncedYet() async throws {
        test = try await TestServer(local: [.init(key: "ITEM0001", fields: ["title": "A"], collections: ["AAAA1111"])])
        FakeZotero.reset(["ITEM0001": ["title": "A", "collections": ["AAAA1111", "BBBB2222"]]])

        let answer = try await test.call("zotero_add_to_collection", ["item_key": "ITEM0001", "collection_key": "CCCC3333"])

        XCTAssertFalse(answer.isError, answer.text)
        XCTAssertEqual(collections("ITEM0001"), ["AAAA1111", "BBBB2222", "CCCC3333"])
    }

    // spectra-scenario: web-api-item-writes / The local database is behind / already in the collection
    func testAddToCollectionWritesNothingWhenTheItemIsInIt() async throws {
        test = try await TestServer(local: [.init(key: "ITEM0001", fields: ["title": "A"])])
        FakeZotero.reset(["ITEM0001": ["title": "A", "collections": ["AAAA1111"]]])

        let answer = try await test.call("zotero_add_to_collection", ["item_key": "ITEM0001", "collection_key": "AAAA1111"])

        XCTAssertFalse(answer.isError, answer.text)
        XCTAssertTrue(answer.text.contains("already in"), answer.text)
        XCTAssertEqual(FakeZotero.writes, [])
    }

    // spectra-scenario: web-api-item-writes / Another client writes in between / conflict while adding to a collection
    func testAddToCollectionReportsAConflictAndOverwritesNothing() async throws {
        test = try await TestServer(local: [.init(key: "ITEM0001", fields: ["title": "A"], collections: ["AAAA1111"])])
        FakeZotero.reset(["ITEM0001": ["title": "A", "collections": ["AAAA1111"]]])
        FakeZotero.change("ITEM0001", afterReadTo: ["collections": ["AAAA1111", "BBBB2222"]])

        let answer = try await test.call("zotero_add_to_collection", ["item_key": "ITEM0001", "collection_key": "CCCC3333"])

        XCTAssertTrue(answer.isError)
        XCTAssertTrue(answer.text.contains("Version conflict"), answer.text)
        XCTAssertEqual(collections("ITEM0001"), ["AAAA1111", "BBBB2222"])
    }

    // spectra-scenario: web-api-item-writes / A child item / attachment has no collection list
    func testAddToCollectionRefusesAnItemWithoutACollectionList() async throws {
        test = try await TestServer(local: [])
        FakeZotero.reset(["FILE0001": ["itemType": "attachment", "parentItem": "ITEM0001"]])

        let answer = try await test.call("zotero_add_to_collection", ["item_key": "FILE0001", "collection_key": "CCCC3333"])

        XCTAssertTrue(answer.isError, answer.text)
        XCTAssertEqual(FakeZotero.writes, [])
    }

    // MARK: - zotero_find_duplicates, action merge

    private func prepareMerge() async throws {
        test = try await TestServer(local: [
            .init(key: "KEEP0001", fields: ["title": "A"], tags: ["shared"], collections: ["AAAA1111"]),
            .init(key: "DUPL0001", fields: ["title": "A", "volume": "9"], tags: ["shared", "dup"], collections: ["CCCC3333"]),
        ])
        FakeZotero.reset([
            "KEEP0001": ["itemType": "journalArticle", "title": "A", "volume": "7", "issue": "",
                         "tags": [["tag": "shared"], ["tag": "kept-new", "type": 1]], "collections": ["AAAA1111", "BBBB2222"]],
            "DUPL0001": ["itemType": "journalArticle", "title": "A", "volume": "9", "issue": "2",
                         "tags": [["tag": "shared", "type": 1], ["tag": "dup"], ["tag": "dup-new"]], "collections": ["CCCC3333", "DDDD4444"]],
        ])
    }

    private func merge(deleting keys: [Value] = ["DUPL0001"]) async throws -> (text: String, isError: Bool) {
        try await test.call("zotero_find_duplicates", ["action": "merge", "keep_key": "KEEP0001", "delete_keys": .array(keys)])
    }

    // spectra-scenario: web-api-item-writes / The local database is behind / unsynced content of both items is kept
    func testMergeKeepsContentThatIsNotSyncedYet() async throws {
        try await prepareMerge()

        let answer = try await merge()

        XCTAssertFalse(answer.isError, answer.text)
        XCTAssertEqual(tags("KEEP0001"), ["shared": 0, "kept-new": 1, "dup": 0, "dup-new": 0])
        XCTAssertEqual(collections("KEEP0001"), ["AAAA1111", "BBBB2222", "CCCC3333", "DDDD4444"])
        XCTAssertEqual(FakeZotero.item("KEEP0001")?.data["volume"] as? String, "7")
        XCTAssertEqual(FakeZotero.item("KEEP0001")?.data["issue"] as? String, "2")
        XCTAssertNil(FakeZotero.item("DUPL0001"))
        XCTAssertEqual(FakeZotero.writes, ["PATCH KEEP0001", "DELETE DUPL0001"])
    }

    // spectra-scenario: web-api-item-writes / An item changes during the merge / kept item changes
    func testMergeDeletesNothingWhenTheKeptItemChanged() async throws {
        try await prepareMerge()
        FakeZotero.change("KEEP0001", afterReadTo: ["volume": "8"])

        let answer = try await merge()

        XCTAssertTrue(answer.isError, answer.text)
        XCTAssertTrue(answer.text.contains("Version conflict"), answer.text)
        XCTAssertEqual(FakeZotero.item("KEEP0001")?.data["volume"] as? String, "8")
        XCTAssertNotNil(FakeZotero.item("DUPL0001"))
    }

    // spectra-scenario: web-api-item-writes / An item changes during the merge / duplicate changes
    func testMergeDoesNotDeleteADuplicateThatChanged() async throws {
        try await prepareMerge()
        FakeZotero.change("DUPL0001", afterReadTo: ["tags": [["tag": "added-meanwhile"]]])

        let answer = try await merge()

        XCTAssertTrue(answer.isError, answer.text)
        XCTAssertNotNil(FakeZotero.item("DUPL0001"))
        XCTAssertTrue(answer.text.contains("Version conflict") && answer.text.contains("DUPL0001"), answer.text)
    }

    // spectra-scenario: web-api-item-writes / The kept item is listed for deletion / kept key among the keys to delete
    func testMergeRefusesToDeleteTheKeptItem() async throws {
        try await prepareMerge()

        let answer = try await merge(deleting: ["DUPL0001", "KEEP0001"])

        XCTAssertTrue(answer.isError, answer.text)
        XCTAssertFalse(answer.text.contains("Write failed"), answer.text)
        XCTAssertEqual(FakeZotero.writes, [])
    }

    /// Merges a journal article with a duplicate that the merge has to refuse.
    private func assertMergeRefuses(_ duplicate: [String: Any]?, line: UInt = #line) async throws {
        try await prepareMerge()
        defer { test.remove() }
        var items: [String: [String: Any]] = ["KEEP0001": ["itemType": "journalArticle", "title": "A", "tags": [], "collections": []]]
        items["DUPL0001"] = duplicate
        FakeZotero.reset(items)

        let answer = try await merge()

        XCTAssertTrue(answer.isError, answer.text, line: line)
        XCTAssertEqual(FakeZotero.writes, [], line: line)
    }

    // spectra-scenario: web-api-item-writes / An item that a merge cannot carry over / attachment, note or annotation
    func testMergeRefusesAnAttachmentNoteOrAnnotation() async throws {
        for type in ["attachment", "note", "annotation"] {
            try await assertMergeRefuses(["itemType": type, "tags": [["tag": "dup"]], "collections": []])
        }
    }

    // spectra-scenario: web-api-item-writes / An item that a merge cannot carry over / duplicate without a tag list
    func testMergeRefusesADuplicateWithoutATagList() async throws {
        try await assertMergeRefuses(["itemType": "journalArticle", "title": "A", "collections": []])
    }

    // spectra-scenario: web-api-item-writes / An item that a merge cannot carry over / duplicate that the server does not have
    func testMergeRefusesADuplicateThatTheServerDoesNotHave() async throws {
        try await assertMergeRefuses(nil)
    }

    // MARK: - Every tool that changes an item or a collection

    // spectra-scenario: web-api-item-writes / The server refuses a request / collection changes before it is deleted
    func testDeletingACollectionThatChangedReportsAConflict() async throws {
        test = try await TestServer(local: [])
        FakeZotero.reset(["COLL0001": ["name": "Reading"]])
        FakeZotero.change("COLL0001", afterReadTo: ["name": "Read"])

        let answer = try await test.call("zotero_delete_collection", ["collection_key": "COLL0001"])

        XCTAssertTrue(answer.isError, answer.text)
        XCTAssertTrue(answer.text.contains("Version conflict"), answer.text)
        XCTAssertNotNil(FakeZotero.item("COLL0001"))
    }

    // spectra-scenario: web-api-item-writes / The server refuses a request / item that the server does not have
    func testAnItemThatCannotBeReadIsNamedAndNotWritten() async throws {
        test = try await TestServer(local: [])
        FakeZotero.reset([:])

        for tool in ["zotero_delete_item", "zotero_set_in_my_publications", "zotero_add_to_collection"] {
            let answer = try await test.call(tool, ["item_key": "ITEM0001", "collection_key": "CCCC3333"])

            XCTAssertTrue(answer.isError, tool)
            XCTAssertTrue(answer.text.contains("404") && answer.text.contains("ITEM0001"), "\(tool): \(answer.text)")
        }
        XCTAssertEqual(FakeZotero.writes, [])
    }

    // spectra-scenario: web-api-item-writes / A read before a write / seven tools that write
    func testNoReadAcceptsACachedAnswer() async throws {
        test = try await TestServer(local: [.init(key: "ITEM0001", fields: ["title": "The Effect Of Sleep On Memory"])])
        let item: [String: Any] = ["itemType": "journalArticle", "title": "The Effect Of Sleep On Memory", "tags": [], "collections": []]
        let calls: [(String, [String: Value])] = [
            ("zotero_add_to_collection", ["item_key": "ITEM0001", "collection_key": "CCCC3333"]),
            ("zotero_set_in_my_publications", ["item_key": "ITEM0001"]),
            ("zotero_delete_item", ["item_key": "ITEM0001"]),
            ("zotero_delete_collection", ["collection_key": "COLL0001"]),
            ("zotero_create_collection", ["name": "Reading"]),
            ("zotero_normalize_titles", ["item_keys": ["ITEM0001"], "dry_run": false]),
            ("zotero_find_duplicates", ["action": "merge", "keep_key": "ITEM0001", "delete_keys": ["ITEM0002"]]),
        ]
        for (tool, arguments) in calls {
            FakeZotero.reset(["ITEM0001": item, "ITEM0002": item, "COLL0001": ["name": "Reading"]])

            _ = try await test.call(tool, arguments)

            XCTAssertGreaterThan(FakeZotero.reads.fromServer, 0, tool)
            XCTAssertEqual(FakeZotero.reads.fromCacheAllowed, 0, tool)
        }
    }

    // spectra-scenario: web-api-item-writes / A key with other characters / kept item under another spelling
    func testMergeRefusesTheKeptItemUnderAnotherSpelling() async throws {
        for spelling in ["KEEP0001?", "KEEP0001#", "./KEEP0001", "KEEP0001/", "KEEP0001\n", "%4BEEP0001", "keep0001", ""] {
            try await prepareMerge()

            let answer = try await merge(deleting: ["DUPL0001", .string(spelling)])

            XCTAssertTrue(answer.isError, "\(spelling): \(answer.text)")
            XCTAssertEqual(FakeZotero.writes, [], spelling)
            test.remove()
        }
    }

    // spectra-scenario: web-api-item-writes / A key with other characters / every tool that takes a key
    func testNoToolSendsARequestForSomethingThatIsNotAKey() async throws {
        test = try await TestServer(local: [])
        FakeZotero.reset(["ITEM0001": ["title": "A", "collections": []]])

        for tool in ["zotero_delete_item", "zotero_set_in_my_publications", "zotero_add_to_collection", "zotero_delete_collection"] {
            let answer = try await test.call(tool, ["item_key": "ITEM0001?", "collection_key": tool == "zotero_delete_collection" ? "ITEM0001?" : "CCCC3333"])

            XCTAssertTrue(answer.isError, tool)
            XCTAssertTrue(answer.text.contains("not a Zotero key"), "\(tool): \(answer.text)")
        }
        XCTAssertEqual(FakeZotero.writes, [])
    }

    // spectra-scenario: web-api-item-writes / A program that uses the library / no function for a caller's list
    func testTheLibraryHasNoFunctionThatTakesACallersList() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/CheZoteroMCPCore")
        let text = try FileManager.default.contentsOfDirectory(at: sources, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }.map { try String(contentsOf: $0, encoding: .utf8) }.joined()

        for name in ["addItemToCollection", "updateTags", "computeMerge"] {
            XCTAssertNil(text.range(of: "public [a-z ]*func \(name)\\b", options: .regularExpression), name)
        }
    }

    // spectra-scenario: web-api-item-writes / A program that uses the library / functions that take a key
    func testTheLibraryRefusesSomethingThatIsNotAKey() async throws {
        FakeZotero.reset(["ITEM0001": ["title": "A"]])
        let api = FakeZotero.makeAPI(), key = "ITEM0001?"
        let calls: [(String, () async throws -> Void)] = [
            ("getItem", { _ = try await api.getItem(itemKey: key) }),
            ("getItemVersion", { _ = try await api.getItemVersion(itemKey: key) }),
            ("getCollectionVersion", { _ = try await api.getCollectionVersion(collectionKey: key) }),
            ("patchItem", { try await api.patchItem(itemKey: key, fields: ["title": "B"], version: 100) }),
            ("deleteItem", { try await api.deleteItem(itemKey: key, version: 100) }),
            ("deleteCollection", { try await api.deleteCollection(collectionKey: key, version: 100) }),
            ("setInPublications", { try await api.setInPublications(itemKey: key, inPublications: true, version: 100) }),
        ]
        for (name, call) in calls {
            do {
                try await call()
                XCTFail("\(name) accepted \(key)")
            } catch {
                XCTAssertTrue(error.localizedDescription.contains("not a Zotero key"), "\(name): \(error.localizedDescription)")
            }
        }
        XCTAssertEqual(FakeZotero.writes, [])
    }

    // MARK: - zotero_normalize_titles

    private func normalize(serverTitle: String, changedMeanwhileTo newTitle: String? = nil) async throws -> (text: String, isError: Bool) {
        test = try await TestServer(local: [.init(key: "ITEM0001", fields: ["title": "The Effect Of Sleep On Memory"])])
        FakeZotero.reset(["ITEM0001": ["title": serverTitle]])
        if let newTitle { FakeZotero.change("ITEM0001", afterReadTo: ["title": newTitle]) }
        return try await test.call("zotero_normalize_titles", ["item_keys": ["ITEM0001"], "dry_run": false])
    }

    // spectra-scenario: web-api-item-writes / The title was changed elsewhere / newer title is kept
    func testNormalizeTitlesKeepsATitleThatIsNotSyncedYet() async throws {
        let answer = try await normalize(serverTitle: "Sleep and memory: a review")

        XCTAssertEqual(FakeZotero.item("ITEM0001")?.data["title"] as? String, "Sleep and memory: a review")
        XCTAssertTrue(answer.text.contains("Failed: ITEM0001"), answer.text)
    }

    // spectra-scenario: web-api-item-writes / Another client writes in between / conflict while normalizing a title
    func testNormalizeTitlesListsAConflictAndOverwritesNothing() async throws {
        let answer = try await normalize(serverTitle: "The Effect Of Sleep On Memory", changedMeanwhileTo: "Sleep and memory")

        XCTAssertEqual(FakeZotero.item("ITEM0001")?.data["title"] as? String, "Sleep and memory")
        XCTAssertTrue(answer.text.contains("Failed: ITEM0001") && answer.text.contains("Version conflict"), answer.text)
    }

    func testNormalizeTitlesWritesATitleThatIsUnchanged() async throws {
        let answer = try await normalize(serverTitle: "The Effect Of Sleep On Memory")

        XCTAssertEqual(FakeZotero.item("ITEM0001")?.data["title"] as? String, "The effect of sleep on memory", answer.text)
    }
}
