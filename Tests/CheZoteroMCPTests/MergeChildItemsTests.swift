import CheMCPKit
import SQLite3
import XCTest
@testable import CheZoteroMCPCore

/// Merging duplicates that have attachments and notes below them (issue #7). The server deletes everything below an item
/// that it deletes, so the merge moves the child items first and deletes nothing when a step fails or its result is unknown.
final class MergeChildItemsTests: XCTestCase {
    private var test: TestServer!

    override func tearDown() {
        test?.remove()
        super.tearDown()
    }

    nonisolated(unsafe) private static let kept: [String: Any] = ["itemType": "journalArticle", "title": "A", "tags": [["tag": "kept"]], "collections": ["AAAA1111"]]
    nonisolated(unsafe) private static let duplicate: [String: Any] = ["itemType": "journalArticle", "title": "A", "tags": [["tag": "dup"]], "collections": ["AAAA1111"]]

    private static func file(below parent: String, _ more: [String: Any] = [:]) -> [String: Any] {
        ["itemType": "attachment", "linkMode": "imported_file", "filename": "paper.pdf", "contentType": "application/pdf", "parentItem": parent, "tags": []].merging(more) { $1 }
    }

    private static func note(below parent: String, _ more: [String: Any] = [:]) -> [String: Any] {
        ["itemType": "note", "note": "<p>read this</p>", "parentItem": parent, "tags": []].merging(more) { $1 }
    }

    /// The kept item with one file, and one duplicate with a file, an annotation in that file, and a note.
    private func prepare(_ more: [String: [String: Any]] = [:], keyCanReadNotes: Bool = true, local: [TestServer.LocalItem] = []) async throws {
        test?.remove()
        test = try await TestServer(local: local)
        FakeZotero.reset([
            "KEEP0001": Self.kept,
            "KEEPFILE": Self.file(below: "KEEP0001"),
            "DUPL0001": Self.duplicate,
            "FILE0001": Self.file(below: "DUPL0001"),
            "ANNO0001": ["itemType": "annotation", "parentItem": "FILE0001", "annotationText": "important"],
            "NOTE0001": Self.note(below: "DUPL0001"),
        ].merging(more) { $1 }, keyCanReadNotes: keyCanReadNotes)
    }

    private func merge(deleting keys: [String] = ["DUPL0001"], into kept: String = "KEEP0001") async throws -> (text: String, isError: Bool) {
        try await test.call("zotero_find_duplicates",
                            ["action": "merge", "keep_key": .string(kept), "delete_keys": .array(keys.map { .string($0) })])
    }

    /// Nothing was deleted: every item that `prepare` made is still on the server.
    private func assertEverythingExists(_ keys: [String] = [], _ message: String = "", line: UInt = #line) {
        for key in ["KEEP0001", "KEEPFILE", "DUPL0001", "FILE0001", "ANNO0001", "NOTE0001"] + keys {
            XCTAssertNotNil(FakeZotero.item(key), "\(key) \(message)", line: line)
        }
        XCTAssertFalse(FakeZotero.item("NOTE0001")?.data["note"] == nil, message, line: line)
    }

    // MARK: - The child items are kept

    // spectra-scenario: web-api-item-writes / A duplicate has child items / file, annotation and note
    func testAttachmentsAndNotesAreMovedToTheKeptItem() async throws {
        try await prepare()

        let answer = try await merge()

        XCTAssertFalse(answer.isError, answer.text)
        XCTAssertEqual(FakeZotero.children("KEEP0001"), ["KEEPFILE", "FILE0001", "NOTE0001"])
        XCTAssertEqual(FakeZotero.children("FILE0001"), ["ANNO0001"])
        XCTAssertEqual(FakeZotero.item("NOTE0001")?.data["note"] as? String, "<p>read this</p>")
        XCTAssertNil(FakeZotero.item("DUPL0001"))
        XCTAssertTrue(answer.text.contains("FILE0001") && answer.text.contains("NOTE0001"), answer.text)
    }

    // spectra-scenario: web-api-item-writes / A duplicate has child items / child item in the trash
    func testAChildItemInTheTrashIsMovedAndStaysThere() async throws {
        try await prepare(["NOTE0002": Self.note(below: "DUPL0001", ["deleted": 1])])

        let answer = try await merge()

        XCTAssertFalse(answer.isError, answer.text)
        XCTAssertEqual(FakeZotero.item("NOTE0002")?.data["parentItem"] as? String, "KEEP0001")
        XCTAssertEqual(FakeZotero.item("NOTE0002")?.data["deleted"] as? Int, 1)
    }

    // spectra-scenario: web-api-item-writes / A duplicate has child items / more child items than one answer lists
    func testChildItemsBeyondOneAnswerAreMoved() async throws {
        let notes = (0..<150).map { String(format: "N%07d", $0) }
        try await prepare(Dictionary(uniqueKeysWithValues: notes.map { ($0, Self.note(below: "DUPL0001")) }))

        let answer = try await merge()

        XCTAssertFalse(answer.isError, answer.text)
        XCTAssertEqual(FakeZotero.children("KEEP0001"), Set(notes + ["KEEPFILE", "FILE0001", "NOTE0001"]))
    }

    // spectra-scenario: web-api-item-writes / A duplicate has child items / two duplicates, one of them named twice
    func testTwoDuplicatesAreDeletedInOneRequest() async throws {
        try await prepare(["DUPL0002": Self.duplicate, "NOTE0002": Self.note(below: "DUPL0002")])

        let answer = try await merge(deleting: ["DUPL0001", "DUPL0002", "DUPL0001"])

        XCTAssertFalse(answer.isError, answer.text)
        XCTAssertEqual(FakeZotero.children("KEEP0001"), ["KEEPFILE", "FILE0001", "NOTE0001", "NOTE0002"])
        XCTAssertEqual(FakeZotero.writes.filter { $0.hasPrefix("DELETE") }, ["DELETE DUPL0001,DUPL0002"])
        XCTAssertNil(FakeZotero.item("DUPL0001"))
        XCTAssertNil(FakeZotero.item("DUPL0002"))
    }

    // MARK: - A step fails, or its result is unknown

    // spectra-scenario: web-api-item-writes / A step of a merge fails / write to the kept item
    func testNothingIsMovedOrDeletedWhenTheWriteToTheKeptItemFails() async throws {
        for failure in [FakeZotero.Failure.status(500), .status(403), .noAnswer(done: false), .noAnswer(done: true)] {
            try await prepare()
            FakeZotero.fail("PATCH KEEP0001", with: failure)

            let answer = try await merge()

            XCTAssertTrue(answer.isError, "\(failure): \(answer.text)")
            XCTAssertEqual(FakeZotero.writes, ["PATCH KEEP0001"], "\(failure)")
            XCTAssertEqual(FakeZotero.children("DUPL0001"), ["FILE0001", "NOTE0001"], "\(failure)")
            XCTAssertTrue(answer.text.contains("can be run again"), answer.text)
            assertEverythingExists([], "\(failure)")
        }
    }

    // spectra-scenario: web-api-item-writes / A step of a merge fails / move of a child item
    func testNothingIsDeletedWhenAChildItemCannotBeMoved() async throws {
        for failure in [FakeZotero.Failure.status(500), .status(403), .noAnswer(done: false), .noAnswer(done: true)] {
            try await prepare()
            FakeZotero.fail("PATCH NOTE0001", with: failure)

            let answer = try await merge()

            XCTAssertTrue(answer.isError, "\(failure): \(answer.text)")
            XCTAssertFalse(FakeZotero.writes.contains { $0.hasPrefix("DELETE") }, "\(failure)")
            assertEverythingExists([], "\(failure)")
            XCTAssertTrue(answer.text.contains("Written to KEEP0001: tags"), answer.text)
            XCTAssertTrue(answer.text.contains("Moved to KEEP0001: FILE0001"), answer.text)
            XCTAssertTrue(answer.text.contains("Not confirmed as moved: NOTE0001"), answer.text)
            XCTAssertTrue(answer.text.contains("Nothing was deleted"), answer.text)
        }
    }

    // spectra-scenario: web-api-item-writes / A step of a merge fails / child item changes before it is moved
    func testNothingIsDeletedWhenAChildItemChanged() async throws {
        try await prepare()
        FakeZotero.change("NOTE0001", to: ["note": "<p>newer</p>"], after: "PATCH KEEP0001")

        let answer = try await merge()

        XCTAssertTrue(answer.isError, answer.text)
        XCTAssertTrue(answer.text.contains("Version conflict"), answer.text)
        XCTAssertEqual(FakeZotero.item("NOTE0001")?.data["note"] as? String, "<p>newer</p>")
        assertEverythingExists()
    }

    // spectra-scenario: web-api-item-writes / A step of a merge fails / the last look at the items
    func testNothingIsDeletedWhenTheItemsCannotBeCheckedAgain() async throws {
        for request in ["GET DUPL0001/children", "GET DUPL0001", "GET KEEP0001"] {
            for failure in [FakeZotero.Failure.status(500), .noAnswer(done: true)] {
                try await prepare()
                FakeZotero.fail(request, occurrence: 2, with: failure)

                let answer = try await merge()

                XCTAssertTrue(answer.isError, "\(request) \(failure): \(answer.text)")
                XCTAssertFalse(FakeZotero.writes.contains { $0.hasPrefix("DELETE") }, "\(request) \(failure)")
                assertEverythingExists([], "\(request) \(failure)")
            }
        }
    }

    // spectra-scenario: web-api-item-writes / A step of a merge fails / the same merge again
    func testTheSameMergeCanBeRunAgainAfterItStopped() async throws {
        for failure in [FakeZotero.Failure.status(500), .noAnswer(done: true)] {
            try await prepare()
            FakeZotero.fail("PATCH NOTE0001", with: failure)
            let first = try await merge()
            XCTAssertTrue(first.isError, first.text)

            let second = try await merge()

            XCTAssertFalse(second.isError, second.text)
            XCTAssertEqual(FakeZotero.children("KEEP0001"), ["KEEPFILE", "FILE0001", "NOTE0001"])
            XCTAssertNil(FakeZotero.item("DUPL0001"))
        }
    }

    // spectra-scenario: web-api-item-writes / A step of a merge fails / deletion without an answer
    func testADeletionWithoutAnAnswerIsReportedAsUnknown() async throws {
        for failure in [FakeZotero.Failure.noAnswer(done: true), .noAnswer(done: false), .status(502)] {
            try await prepare()
            FakeZotero.fail("DELETE DUPL0001", with: failure)

            let answer = try await merge()

            XCTAssertTrue(answer.isError, answer.text)
            XCTAssertTrue(answer.text.contains("not known whether the server deleted them"), "\(failure): \(answer.text)")
            XCTAssertFalse(answer.text.contains("Nothing was deleted"), answer.text)
            XCTAssertFalse(answer.text.contains("can be run again"), answer.text)
            XCTAssertTrue(answer.text.contains("the merge is complete"), answer.text)
            XCTAssertEqual(FakeZotero.children("KEEP0001"), ["KEEPFILE", "FILE0001", "NOTE0001"])
        }
    }

    // spectra-scenario: web-api-item-writes / A step of a merge fails / deletion that the server refuses
    func testARefusedDeletionDeletesNothing() async throws {
        try await prepare()
        FakeZotero.fail("DELETE DUPL0001", with: .status(403))

        let answer = try await merge()

        XCTAssertTrue(answer.isError, answer.text)
        XCTAssertTrue(answer.text.contains("Nothing was deleted") && answer.text.contains("403"), answer.text)
        assertEverythingExists()
    }

    // MARK: - Another client writes during the merge

    // spectra-scenario: web-api-item-writes / The library changes during a merge / new child item after the first look
    func testAChildItemThatIsAddedDuringTheMergeIsNotDeleted() async throws {
        try await prepare()
        FakeZotero.change("NOTE0002", to: Self.note(below: "DUPL0001"), after: "PATCH NOTE0001")

        let answer = try await merge()

        XCTAssertTrue(answer.isError, answer.text)
        XCTAssertTrue(answer.text.contains("NOTE0002"), answer.text)
        assertEverythingExists(["NOTE0002"])
    }

    // spectra-scenario: web-api-item-writes / The library changes during a merge / new child item after the last look
    func testAChildItemThatIsAddedJustBeforeTheDeletionIsNotDeleted() async throws {
        for request in ["GET DUPL0001/children", "GET DUPL0001", "GET KEEP0001"] {
            try await prepare()
            FakeZotero.change("NOTE0002", to: Self.note(below: "DUPL0001"), after: request, occurrence: 2)

            let answer = try await merge()

            XCTAssertTrue(answer.isError, "\(request): \(answer.text)")
            XCTAssertTrue(answer.text.contains("Version conflict"), "\(request): \(answer.text)")
            assertEverythingExists(["NOTE0002"], request)
        }
    }

    // spectra-scenario: web-api-item-writes / The library changes during a merge / new child item below a duplicate that was checked
    func testAChildItemThatIsAddedWhileTheNextDuplicateIsCheckedIsNotDeleted() async throws {
        try await prepare(["DUPL0002": Self.duplicate])
        FakeZotero.change("NOTE0002", to: Self.note(below: "DUPL0001"), after: "GET DUPL0001/children", occurrence: 2)

        let answer = try await merge(deleting: ["DUPL0001", "DUPL0002"])

        XCTAssertTrue(answer.isError, answer.text)
        XCTAssertTrue(answer.text.contains("Version conflict"), answer.text)
        assertEverythingExists(["DUPL0002", "NOTE0002"])
    }

    // spectra-scenario: web-api-item-writes / The library changes during a merge / kept item is deleted, trashed or loses what it got
    func testNothingIsDeletedWhenTheKeptItemIsNoLongerWhatTheMergeMade() async throws {
        let changes: [(String, [String: Any]?)] = [
            ("deleted", nil), ("in the trash", ["deleted": 1]), ("without the tag", ["tags": [["tag": "kept"]]]),
            ("without the collection", ["collections": ["AAAA1111"]]), ("without the field", ["volume": ""]),
        ]
        for (name, change) in changes {
            try await prepare(["DUPL0001": Self.duplicate.merging(["collections": ["BBBB2222"], "volume": "7"]) { $1 }])
            FakeZotero.change("KEEP0001", to: change, after: "PATCH NOTE0001")

            let answer = try await merge()

            XCTAssertTrue(answer.isError, "\(name): \(answer.text)")
            XCTAssertFalse(FakeZotero.writes.contains { $0.hasPrefix("DELETE") }, name)
            XCTAssertNotNil(FakeZotero.item("DUPL0001"), name)
        }
    }

    /// A merge with nothing to add and nothing to move sends no write before the deletion, so no version is checked by one.
    func testNothingIsDeletedWhenTheKeptItemIsGoneAndNothingHadToBeWritten() async throws {
        test = try await TestServer(local: [])
        FakeZotero.reset(["KEEP0001": Self.kept, "DUPL0001": Self.kept])
        FakeZotero.change("KEEP0001", to: nil, after: "GET DUPL0001")

        assertRefused(try await merge(), saying: "404")
        XCTAssertNotNil(FakeZotero.item("DUPL0001"))
    }

    // spectra-scenario: web-api-item-writes / The library changes during a merge / one of two duplicates changes
    func testNoDuplicateIsDeletedWhenOneOfThemChanged() async throws {
        try await prepare(["DUPL0002": Self.duplicate])
        FakeZotero.change("DUPL0002", to: ["title": "B"], after: "PATCH NOTE0001")

        let answer = try await merge(deleting: ["DUPL0001", "DUPL0002"])

        XCTAssertTrue(answer.isError, answer.text)
        XCTAssertTrue(answer.text.contains("DUPL0002"), answer.text)
        assertEverythingExists(["DUPL0002"])
    }

    // MARK: - Child items that only the Zotero app has

    private static func local(_ notes: [(key: String, synced: Bool)]) -> [TestServer.LocalItem] {
        [.init(key: "DUPL0001", fields: ["title": "A"], notes: notes)]
    }

    // spectra-scenario: web-api-item-writes / The Zotero app has child items that the server does not know / new note that is not synced yet
    func testMergeIsRefusedWhenAChildItemIsNotSyncedYet() async throws {
        try await prepare(local: Self.local([("NOTE0001", true), ("LOCAL001", false)]))

        let answer = try await merge()

        assertRefused(answer, saying: "LOCAL001")
        XCTAssertTrue(answer.text.contains("let Zotero sync, then quit Zotero, then merge"), answer.text)
        assertEverythingExists()
    }

    // spectra-scenario: web-api-item-writes / The Zotero app has child items that the server does not know / new note during the merge
    func testNothingIsDeletedWhenAChildItemIsAddedInTheZoteroAppDuringTheMerge() async throws {
        try await prepare(local: Self.local([("NOTE0001", true)]))
        let server = test!
        FakeZotero.after("PATCH NOTE0001") {
            server.changeLocally("INSERT INTO items VALUES (2000, 1, 1, 'LOCAL001', '', '', 0); INSERT INTO itemAttachments VALUES (2000, 1)")
        }

        let answer = try await merge()

        XCTAssertTrue(answer.isError, answer.text)
        XCTAssertTrue(answer.text.contains("LOCAL001"), answer.text)
        assertEverythingExists()
    }

    // spectra-scenario: web-api-item-writes / The Zotero app has child items that the server does not know / move that the Zotero app has not seen yet
    func testAChildItemThatWasMovedOnTheServerOnlyDoesNotStopTheMerge() async throws {
        try await prepare(["NOTE0001": Self.note(below: "KEEP0001")], local: Self.local([("NOTE0001", true)]))

        let answer = try await merge()

        XCTAssertFalse(answer.isError, answer.text)
        XCTAssertNil(FakeZotero.item("DUPL0001"))
    }

    // spectra-scenario: web-api-item-writes / The Zotero app has child items that the server does not know / database that cannot be read
    func testMergeIsRefusedWhenTheLocalDatabaseIsLocked() async throws {
        try await prepare(local: Self.local([("NOTE0001", true)]))
        var zotero: OpaquePointer?
        defer { sqlite3_close(zotero) }
        XCTAssertEqual(sqlite3_open(test.folder.appendingPathComponent("zotero.sqlite").path, &zotero), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(zotero, "BEGIN EXCLUSIVE", nil, nil, nil), SQLITE_OK)

        let answer = try await merge()

        assertRefused(answer, saying: "locked")
        XCTAssertTrue(answer.text.contains("quit Zotero"), answer.text)
    }

    // spectra-scenario: web-api-item-writes / The Zotero app has child items that the server does not know / same key in another library
    func testUnsyncedChildItemsAreLookedUpInTheLibraryOfTheMerge() async throws {
        test = try await TestServer(local: Self.local([("LOCAL001", false)]))
        test.changeLocally("""
            INSERT INTO items VALUES (3000, 22, 2, 'DUPL0001', '', '', 1), (3001, 1, 2, 'GROUP001', '', '', 0);
            INSERT INTO itemNotes VALUES (3001, 3000)
            """)
        let reader = try ZoteroReader(dbPath: test.folder.appendingPathComponent("zotero.sqlite").path)

        XCTAssertEqual(try reader.unsyncedChildKeys(itemKey: "DUPL0001", target: .user), ["LOCAL001"])
        XCTAssertEqual(try reader.unsyncedChildKeys(itemKey: "DUPL0001", target: .group(77)), ["GROUP001"])
        XCTAssertEqual(try reader.unsyncedChildKeys(itemKey: "DUPL0001", target: .group(78)), [])
    }

    // MARK: - What a merge refuses before it writes

    private func assertRefused(_ answer: (text: String, isError: Bool), saying words: String, line: UInt = #line) {
        XCTAssertTrue(answer.isError, answer.text, line: line)
        XCTAssertTrue(answer.text.contains(words), answer.text, line: line)
        XCTAssertTrue(answer.text.contains("Nothing was changed"), answer.text, line: line)
        XCTAssertEqual(FakeZotero.writes, [], line: line)
    }

    // spectra-scenario: web-api-item-writes / An item that a merge cannot carry over / key without access to notes
    func testMergeIsRefusedWhenTheKeyCannotReadNotes() async throws {
        try await prepare(keyCanReadNotes: false)

        assertRefused(try await merge(), saying: "notes")
    }

    // spectra-scenario: web-api-item-writes / An item that a merge cannot carry over / kept item in the trash
    func testMergeIsRefusedWhenTheKeptItemIsInTheTrash() async throws {
        try await prepare(["KEEP0001": Self.kept.merging(["deleted": 1]) { $1 }])

        assertRefused(try await merge(), saying: "trash")
    }

    // spectra-scenario: web-api-item-writes / An item that a merge cannot carry over / answer about the trash that is not clear
    func testAnUnclearAnswerAboutTheTrashCountsAsInTheTrash() async throws {
        let unclear: [Any] = ["yes", NSNull(), true, 7, [1]]
        for deleted in unclear {
            try await prepare(["KEEP0001": Self.kept.merging(["deleted": deleted]) { $1 }])
            assertRefused(try await merge(), saying: "is in the trash, or the server gives no clear answer about that")
        }
        for deleted: Any in [false, 0] {
            try await prepare(["KEEP0001": Self.kept.merging(["deleted": deleted]) { $1 }])
            let answer = try await merge()
            XCTAssertFalse(answer.isError, answer.text)
        }
    }

    // spectra-scenario: web-api-item-writes / An item that a merge cannot carry over / incomplete list of child items
    func testMergeIsRefusedWhenTheListOfChildItemsIsNotComplete() async throws {
        for wrongAnswers in 1...2 {
            try await prepare()
            for occurrence in 1...wrongAnswers {
                FakeZotero.fail("GET DUPL0001/children", occurrence: occurrence, with: .incompleteList)
            }

            assertRefused(try await merge(), saying: "not complete")
        }
        try await prepare(Dictionary(uniqueKeysWithValues: (0..<150).map { (String(format: "N%07d", $0), Self.note(below: "DUPL0001")) }))
        FakeZotero.change("OTHER001", to: ["title": "B"], after: "GET DUPL0001/children")
        let changed = try await merge()
        assertRefused(changed, saying: "Version conflict")
        XCTAssertFalse(changed.text.contains("Write failed"), changed.text)
        try await prepare()
        FakeZotero.fail("GET DUPL0001/children", with: .status(500))

        assertRefused(try await merge(), saying: "500")
    }

    // spectra-scenario: web-api-item-writes / A step of a merge fails / read before the first write
    func testAFailedReadBeforeTheFirstWriteSaysThatNothingWasChanged() async throws {
        for request in ["GET KEEP0001", "GET DUPL0001", "GET /keys/current", "GET DUPL0001/children"] {
            for failure in [FakeZotero.Failure.status(500), .noAnswer(done: true)] {
                try await prepare()
                FakeZotero.fail(request, with: failure)

                assertRefused(try await merge(), saying: "Error")
            }
        }
    }

    // spectra-scenario: web-api-item-writes / A step of a merge fails / missing parameter
    func testAMissingParameterSaysThatNothingWasChanged() async throws {
        try await prepare()

        assertRefused(try await merge(deleting: []), saying: "delete_keys")
        assertRefused(try await merge(into: ""), saying: "keep_key")
    }

    // spectra-scenario: web-api-item-writes / An item that a merge cannot carry over / more than 50 duplicates
    func testMergeIsRefusedWhenOneRequestCannotDeleteAllDuplicates() async throws {
        let keys = (0..<51).map { String(format: "D%07d", $0) }
        try await prepare(Dictionary(uniqueKeysWithValues: keys.map { ($0, Self.duplicate) }))

        assertRefused(try await merge(deleting: keys), saying: "50")
    }
}
