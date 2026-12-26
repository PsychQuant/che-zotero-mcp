import CheMCPKit
import SQLite3
import XCTest
@testable import CheZoteroMCPCore

/// A merge first looks for changes that only the Zotero app on this computer has (issue #21): in the databases that the
/// app really uses, and for the item to keep too.
final class UnsyncedChangesTests: XCTestCase {
    private var test: TestServer!

    override func setUp() async throws {
        test = try await TestServer(local: Self.local())
        FakeZotero.reset([
            "KEEP0001": ["itemType": "journalArticle", "title": "A", "tags": [], "collections": []],
            "DUPL0001": ["itemType": "journalArticle", "title": "A", "tags": [], "collections": []],
            "NOTE0001": ["itemType": "note", "note": "<p>read this</p>", "parentItem": "DUPL0001", "tags": []],
        ])
    }

    override func tearDown() {
        test?.remove()
        super.tearDown()
    }

    /// Both items as Zotero has them, everything synced except the notes that are named here.
    private static func local(unsyncedBelowDuplicate notes: [String] = []) -> [TestServer.LocalItem] {
        [.init(key: "KEEP0001", fields: ["title": "A"]),
         .init(key: "DUPL0001", fields: ["title": "A"], notes: [("NOTE0001", true)] + notes.map { ($0, false) })]
    }

    private func merge() async throws -> (text: String, isError: Bool) {
        try await test.call("zotero_find_duplicates",
                            ["action": "merge", "keep_key": "KEEP0001", "delete_keys": .array(["DUPL0001"])])
    }

    private func assertRefused(_ answer: (text: String, isError: Bool), saying words: String,
                               advice: String = "let Zotero sync, then quit Zotero, then merge", line: UInt = #line) {
        XCTAssertTrue(answer.isError, answer.text, line: line)
        XCTAssertTrue(answer.text.contains(words), "\(words): \(answer.text)", line: line)
        XCTAssertTrue(answer.text.contains("Nothing was changed"), answer.text, line: line)
        XCTAssertTrue(answer.text.contains(advice), "\(advice): \(answer.text)", line: line)
        XCTAssertEqual(FakeZotero.writes, [], line: line)
        XCTAssertNotNil(FakeZotero.item("DUPL0001"), line: line)
    }

    private func assertMerged(_ answer: (text: String, isError: Bool), line: UInt = #line) {
        XCTAssertFalse(answer.isError, answer.text, line: line)
        XCTAssertNil(FakeZotero.item("DUPL0001"), line: line)
        XCTAssertEqual(FakeZotero.children("KEEP0001"), ["NOTE0001"], line: line)
    }

    // MARK: - The databases that Zotero uses

    // spectra-scenario: web-api-item-writes / Zotero keeps its data in another folder / old database in the standard folder
    func testTheDatabaseInTheDataFolderOfZoteroIsChecked() async throws {
        let moved = try test.addDataFolder("moved \"資料\" \\", local: Self.local(unsyncedBelowDuplicate: ["LOCAL001"]))
        try test.setProfiles([TestServer.settings(dataFolder: moved)])

        assertRefused(try await merge(), saying: "LOCAL001")
    }

    // spectra-scenario: web-api-item-writes / Zotero keeps its data in another folder / several profiles
    func testTheDatabaseOfEveryProfileIsChecked() async throws {
        let second = try test.addDataFolder("second", local: Self.local(unsyncedBelowDuplicate: ["LOCAL001"]))
        try test.setProfiles([TestServer.settings(dataFolder: test.folder.path), nil, TestServer.settings(dataFolder: second)])

        assertRefused(try await merge(), saying: "LOCAL001")
    }

    // spectra-scenario: web-api-item-writes / Zotero keeps its data in another folder / database that no profile uses
    func testADatabaseThatNoProfileUsesDoesNotStopTheMerge() async throws {
        let moved = try test.addDataFolder("moved", local: Self.local())
        try test.setProfiles([nil, TestServer.settings(dataFolder: moved)])
        test.changeLocally("UPDATE items SET synced = 0")

        assertMerged(try await merge())
    }

    // spectra-scenario: web-api-item-writes / Zotero keeps its data in another folder / folder that is not certain
    func testMergeIsRefusedWhenItIsNotCertainWhichDatabaseZoteroUses() async throws {
        let good = TestServer.settings(dataFolder: test.folder.path)
        let start = "Start Zotero once", remove = "remove it in the profile manager"
        let cases: [(name: String, settings: [String?], words: String, advice: String)] = [
            ("no profile", [], "no Zotero profile", start),
            ("never started", [nil], "no Zotero profile", start),
            ("folder not named", [good, "user_pref(\"extensions.zotero.useDataDir\", true);\n"], "1.test do not say", remove),
            ("folder not in use", [good.replacingOccurrences(of: "true", with: "false")], "0.test do not say", remove),
            ("not a full path", [TestServer.settings(dataFolder: "Zotero")], "0.test do not say", remove),
            ("value that cannot be read", [good.replacingOccurrences(of: "/", with: "\\x2f")], "0.test do not say", remove),
            ("no database", [good, TestServer.settings(dataFolder: "\(test.folder.path)/gone")], "gone/zotero.sqlite, which was not found", remove),
        ]
        for (name, settings, words, advice) in cases {
            try test.setProfiles(settings)
            let answer = try await merge()
            XCTAssertTrue(answer.isError, name)
            assertRefused(answer, saying: words, advice: advice)
            XCTAssertFalse(answer.text.contains("let Zotero sync"), name)
        }

        let app = test.folder.appendingPathComponent("Zotero settings"), files = FileManager.default
        let settings = app.appendingPathComponent("Profiles/1.test/prefs.js")
        try test.setProfiles([good, good])
        try Data([0x66, 0xff]).write(to: settings)
        assertRefused(try await merge(), saying: "1.test cannot be read", advice: remove)
        try files.removeItem(at: settings)
        try files.createSymbolicLink(at: settings, withDestinationURL: app.appendingPathComponent("gone"))
        assertRefused(try await merge(), saying: "1.test cannot be read", advice: remove)
        try files.removeItem(at: settings.deletingLastPathComponent())
        assertRefused(try await merge(), saying: "1.test cannot be read", advice: remove)
        let list = app.appendingPathComponent("profiles.ini")
        try (String(contentsOf: list, encoding: .utf8) + "[Profile2]\nName=x\n").write(to: list, atomically: true, encoding: .utf8)
        assertRefused(try await merge(), saying: "has no path", advice: remove)
        try files.removeItem(at: app)
        assertRefused(try await merge(), saying: "profiles.ini cannot be read", advice: start)
    }

    func testAProfileOutsideTheFolderOfTheAppIsChecked() async throws {
        let moved = try test.addDataFolder("moved", local: Self.local(unsyncedBelowDuplicate: ["LOCAL001"]))
        let profile = test.folder.appendingPathComponent("elsewhere")
        try FileManager.default.createDirectory(at: profile, withIntermediateDirectories: true)
        try TestServer.settings(dataFolder: moved).write(to: profile.appendingPathComponent("prefs.js"), atomically: true, encoding: .utf8)
        try "[Install1]\r\nDefault=x\r\n[Profile0]\r\nIsRelative=0\r\nPath=\(profile.path)\r\n"
            .write(to: test.folder.appendingPathComponent("Zotero settings/profiles.ini"), atomically: true, encoding: .utf8)

        assertRefused(try await merge(), saying: "LOCAL001")
    }

    // MARK: - The item to keep

    private static let trashed = "UPDATE items SET synced = 0 WHERE key = 'KEEP0001'"
    private static let deleted = "DELETE FROM items WHERE key = 'KEEP0001'; INSERT INTO syncDeleteLog VALUES (3, 1, 'KEEP0001', '')"

    // spectra-scenario: web-api-item-writes / The kept item has changes that the server does not know / kept item in the trash of this computer
    func testMergeIsRefusedWhenTheKeptItemHasChangesThatAreNotSynced() async throws {
        test.changeLocally(Self.trashed)

        assertRefused(try await merge(), saying: "KEEP0001")
    }

    // spectra-scenario: web-api-item-writes / The kept item has changes that the server does not know / kept item deleted on this computer
    func testMergeIsRefusedWhenTheKeptItemWasDeletedInTheZoteroApp() async throws {
        test.changeLocally(Self.deleted)

        assertRefused(try await merge(), saying: "KEEP0001")
    }

    // spectra-scenario: web-api-item-writes / The kept item has changes that the server does not know / change during the merge
    func testNothingIsDeletedWhenTheKeptItemChangesInTheZoteroAppDuringTheMerge() async throws {
        for change in [Self.trashed, Self.deleted] {
            test.remove()
            try await setUp()
            let server = test!
            FakeZotero.after("PATCH NOTE0001") { server.changeLocally(change) }

            let answer = try await merge()

            XCTAssertTrue(answer.isError, answer.text)
            XCTAssertTrue(answer.text.contains("KEEP0001, that it has not synced yet"), answer.text)
            XCTAssertTrue(answer.text.contains("Nothing was deleted"), answer.text)
            XCTAssertNotNil(FakeZotero.item("DUPL0001"))
        }
    }

    // spectra-scenario: web-api-item-writes / The kept item has changes that the server does not know / same key somewhere else
    func testOnlyTheItemInTheLibraryOfTheMergeCounts() async throws {
        test.changeLocally("""
            INSERT INTO items VALUES (3000, 22, 2, 'KEEP0001', '', '', 0);
            INSERT INTO syncDeleteLog VALUES (3, 2, 'KEEP0002', ''), (1, 1, 'KEEP0001', '')
            """)
        let reader = try ZoteroReader(dbPath: test.folder.appendingPathComponent("zotero.sqlite").path)

        XCTAssertFalse(try reader.hasUnsyncedChanges(itemKey: "KEEP0001", target: .user))
        XCTAssertTrue(try reader.hasUnsyncedChanges(itemKey: "KEEP0001", target: .group(77)))
        XCTAssertFalse(try reader.hasUnsyncedChanges(itemKey: "KEEP0002", target: .user))
        XCTAssertTrue(try reader.hasUnsyncedChanges(itemKey: "KEEP0002", target: .group(77)))
        XCTAssertFalse(try reader.hasUnsyncedChanges(itemKey: "KEEP0002", target: .group(78)))
        assertMerged(try await merge())
    }

    // MARK: - A database that cannot be read

    // spectra-scenario: web-api-item-writes / The Zotero app has child items that the server does not know / database that is locked after a first query
    func testALockIsAnErrorForAConnectionThatAlreadyAnsweredAQuery() throws {
        let path = test.folder.appendingPathComponent("zotero.sqlite").path
        let reader = try ZoteroReader(dbPath: path)
        XCTAssertEqual(try reader.unsyncedChildKeys(itemKey: "DUPL0001", target: .user), [])
        XCTAssertFalse(try reader.hasUnsyncedChanges(itemKey: "KEEP0001", target: .user))
        var zotero: OpaquePointer?
        defer { sqlite3_close(zotero) }
        XCTAssertEqual(sqlite3_open(path, &zotero), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(zotero, "BEGIN EXCLUSIVE", nil, nil, nil), SQLITE_OK)

        XCTAssertThrowsError(try reader.unsyncedChildKeys(itemKey: "DUPL0001", target: .user)) {
            XCTAssertTrue($0.localizedDescription.contains("locked"), $0.localizedDescription)
        }
        XCTAssertThrowsError(try reader.hasUnsyncedChanges(itemKey: "KEEP0001", target: .user)) {
            XCTAssertTrue($0.localizedDescription.contains("locked"), $0.localizedDescription)
        }
    }

    /// Later versions of Zotero use a write-ahead log, where `BEGIN EXCLUSIVE` does not stop a reader but this mode does.
    func testMergeIsRefusedWhileZoteroHoldsItsWriteAheadLog() async throws {
        var zotero: OpaquePointer?
        defer { sqlite3_close(zotero) }
        XCTAssertEqual(sqlite3_open(test.folder.appendingPathComponent("zotero.sqlite").path, &zotero), SQLITE_OK)
        let start = "PRAGMA locking_mode = EXCLUSIVE; PRAGMA journal_mode = WAL; UPDATE items SET key = key"
        XCTAssertEqual(sqlite3_exec(zotero, start, nil, nil, nil), SQLITE_OK)

        assertRefused(try await merge(), saying: "database is locked")
    }

    // MARK: - What the tool tells the caller

    // spectra-scenario: web-api-item-writes / The Zotero app has child items that the server does not know / description of the tool
    func testTheToolDescriptionSaysToSyncAndThenQuitZotero() throws {
        let tool = try XCTUnwrap(test.server.tools.first { $0.name == "zotero_find_duplicates" })

        XCTAssertTrue(try XCTUnwrap(tool.description).contains("let Zotero sync, then quit Zotero"))
    }
}
