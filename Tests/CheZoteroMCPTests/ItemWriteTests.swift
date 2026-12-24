import MCP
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
                         "tags": [["tag": "shared"], ["tag": "dup"], ["tag": "dup-new"]], "collections": ["CCCC3333", "DDDD4444"]],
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

        XCTAssertNotNil(FakeZotero.item("DUPL0001"))
        XCTAssertTrue(answer.text.contains("DUPL0001: Version conflict"), answer.text)
    }

    // spectra-scenario: web-api-item-writes / The kept item is listed for deletion / kept key among the keys to delete
    func testMergeRefusesToDeleteTheKeptItem() async throws {
        try await prepareMerge()

        let answer = try await merge(deleting: ["DUPL0001", "KEEP0001"])

        XCTAssertTrue(answer.isError, answer.text)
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

    // MARK: - zotero_normalize_titles

    private func normalize(serverTitle: String) async throws -> (text: String, isError: Bool) {
        test = try await TestServer(local: [.init(key: "ITEM0001", fields: ["title": "The Effect Of Sleep On Memory"])])
        FakeZotero.reset(["ITEM0001": ["title": serverTitle]])
        return try await test.call("zotero_normalize_titles", ["item_keys": ["ITEM0001"], "dry_run": false])
    }

    // spectra-scenario: web-api-item-writes / The title was changed elsewhere / newer title is kept
    func testNormalizeTitlesKeepsATitleThatIsNotSyncedYet() async throws {
        let answer = try await normalize(serverTitle: "Sleep and memory: a review")

        XCTAssertEqual(FakeZotero.item("ITEM0001")?.data["title"] as? String, "Sleep and memory: a review")
        XCTAssertTrue(answer.text.contains("Failed: ITEM0001"), answer.text)
    }

    func testNormalizeTitlesWritesATitleThatIsUnchanged() async throws {
        let answer = try await normalize(serverTitle: "The Effect Of Sleep On Memory")

        XCTAssertEqual(FakeZotero.item("ITEM0001")?.data["title"] as? String, "The effect of sleep on memory", answer.text)
    }
}
