import CheMCPKit
import SQLite3
import XCTest
@testable import CheZoteroMCPCore

/// The check for something that exists already, before a collection or an item is created (issue #9).
final class DuplicateCheckTests: XCTestCase {
    private var test: TestServer!

    override func setUp() async throws {
        test = try await TestServer(local: [])
    }

    override func tearDown() {
        test?.remove()
        super.tearDown()
    }

    private let postItem = "POST /users/1/items"
    private let postCollection = "POST /users/1/collections"
    private let getItems = "GET /users/1/items"
    private let getCollections = "GET /users/1/collections"

    /// More objects than fit on one page of 100, and `last` at the end.
    private func manyPages(_ last: [String: Any], of data: [String: Any]) -> [String: [String: Any]] {
        var all: [String: [String: Any]] = ["ZZZZ9999": last]
        for index in 0..<230 { all[String(format: "AAAA%04d", index)] = data }
        return all
    }

    private func createItem(doi: String) async throws -> (text: String, isError: Bool) {
        try await test.call("zotero_create_item", ["title": "New", "doi": .string(doi)])
    }

    private func assertRefused(_ answer: (text: String, isError: Bool), saying texts: String..., file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(answer.isError, answer.text, file: file, line: line)
        for text in texts { XCTAssertTrue(answer.text.contains(text), answer.text, file: file, line: line) }
        XCTAssertEqual(FakeZotero.writes, [], file: file, line: line)
    }

    // MARK: - Collections

    // spectra-scenario: web-api-item-writes / The collection exists already / on a later page
    func testACollectionOnALaterPageIsFound() async throws {
        FakeZotero.reset([:], collections: manyPages(["name": "Reading", "parentCollection": false], of: ["name": "Other", "parentCollection": false]))

        let answer = try await test.call("zotero_create_collection", ["name": "Reading"])

        XCTAssertTrue(answer.text.contains("already exists [key: ZZZZ9999]"), answer.text)
        XCTAssertEqual(FakeZotero.writes, [])
    }

    // spectra-scenario: web-api-item-writes / The collection exists already / below another collection
    func testACollectionElsewhereWithTheSameNameIsAnotherCollection() async throws {
        FakeZotero.reset([:], collections: [
            "TOPS0001": ["name": "Methods", "parentCollection": false],
            "BELOW001": ["name": "Reading", "parentCollection": "TOPS0001"],
        ])

        let below = try await test.call("zotero_create_collection", ["name": "Reading", "parent_key": "TOPS0001"])
        let top = try await test.call("zotero_create_collection", ["name": "Reading"])
        let wrongPlace = try await test.call("zotero_create_collection", ["name": "Methods", "parent_key": "TOPS0001"])

        XCTAssertTrue(below.text.contains("already exists [key: BELOW001]"), below.text)
        XCTAssertTrue(top.text.contains("Collection created"), top.text)
        XCTAssertTrue(wrongPlace.text.contains("Collection created"), wrongPlace.text)
    }

    // spectra-scenario: web-api-item-writes / The collection exists already / collection in the trash
    func testACollectionInTheTrashDoesNotCount() async throws {
        FakeZotero.reset([:], collections: ["TRASH001": ["name": "Reading", "parentCollection": false, "deleted": true]])

        let answer = try await test.call("zotero_create_collection", ["name": "Reading"])

        XCTAssertTrue(answer.text.contains("Collection created"), answer.text)
    }

    // spectra-scenario: web-api-item-writes / The check cannot be made / list of collections
    func testNoCollectionIsCreatedWhenTheListCannotBeRead() async throws {
        for failure in [FakeZotero.Failure.status(500), .noAnswer(done: false), .incompleteList] {
            FakeZotero.reset([:], collections: ["OTHER001": ["name": "Other", "parentCollection": false]])
            for request in 1...2 { FakeZotero.fail(getCollections, occurrence: request, with: failure) }

            assertRefused(try await test.call("zotero_create_collection", ["name": "Reading"]), saying: "Reading", "nothing was created")
        }
    }

    // MARK: - Items by DOI

    // spectra-scenario: web-api-item-writes / An item with the DOI exists already / last of many items
    func testAnItemOnALaterPageIsFound() async throws {
        FakeZotero.reset(manyPages(["itemType": "journalArticle", "title": "Old", "DOI": "10.1000/Abc"], of: ["itemType": "journalArticle", "title": "Other", "DOI": ""]))

        for doi in ["10.1000/abc", "https://doi.org/10.1000/ABC", "http://dx.doi.org/10.1000/abc", "https://www.doi.org/10.1000%2Fabc", "10.1000%2Fabc", " doi:10.1000/abc "] {
            let created = try await createItem(doi: doi)
            let added = try await test.call("zotero_add_item_by_doi", ["doi": .string(doi)])

            XCTAssertTrue(created.text.contains("already exists [key: ZZZZ9999]"), created.text)
            XCTAssertTrue(added.text.contains("already exists [key: ZZZZ9999]"), added.text)
        }
        XCTAssertEqual(FakeZotero.writes, [])
    }

    // spectra-scenario: web-api-item-writes / An item with the DOI exists already / other ways to write it
    func testADOIThatTheLibraryWritesInAnotherWayIsFound() async throws {
        FakeZotero.reset([
            "BOOK0001": ["itemType": "book", "title": "Book", "extra": "Citation Key: b\nDOI: 10.1000/book"],
            "LINK0001": ["itemType": "journalArticle", "title": "Link", "DOI": "https://doi.org/10.1000/link"],
        ])

        let book = try await createItem(doi: "10.1000/book")
        let link = try await createItem(doi: "10.1000/link")

        XCTAssertTrue(book.text.contains("already exists [key: BOOK0001]"), book.text)
        XCTAssertTrue(link.text.contains("already exists [key: LINK0001]"), link.text)
    }

    // spectra-scenario: web-api-item-writes / An item with the DOI exists already / added after the first check
    func testChangesAfterTheFirstCheckCount() async throws {
        FakeZotero.reset(manyPages(["itemType": "journalArticle", "title": "Old", "DOI": "10.1000/old"], of: ["itemType": "journalArticle", "title": "Other"]))

        let first = try await createItem(doi: "10.1000/new")
        let readsOfTheFirstCheck = FakeZotero.reads.fromServer
        let again = try await createItem(doi: "10.1000/new")
        FakeZotero.change("CLIENT01", to: ["itemType": "journalArticle", "title": "By another client", "DOI": "10.1000/client"], after: getItems)
        _ = try await createItem(doi: "10.1000/third")
        let client = try await createItem(doi: "10.1000/client")

        XCTAssertTrue(first.text.contains("Item created"), first.text)
        XCTAssertEqual(readsOfTheFirstCheck, 3)
        XCTAssertTrue(again.text.contains("already exists"), again.text)
        XCTAssertTrue(client.text.contains("already exists [key: CLIENT01]"), client.text)
        XCTAssertLessThanOrEqual(FakeZotero.reads.fromServer, readsOfTheFirstCheck + 6)
        XCTAssertEqual(FakeZotero.writes, [postItem, postItem])
    }

    // spectra-scenario: web-api-item-writes / An item with the DOI exists already / gone after the first check
    func testAnItemThatIsGoneDoesNotCount() async throws {
        let article: (String) -> [String: Any] = { ["itemType": "journalArticle", "title": "A", "DOI": $0] }
        FakeZotero.reset(["DELETED1": article("10.1000/deleted"), "TRASHED1": article("10.1000/trashed"), "CHANGED1": article("10.1000/changed")])
        _ = try await createItem(doi: "10.1000/changed")
        FakeZotero.change("DELETED1", to: nil, after: getItems)
        FakeZotero.change("TRASHED1", to: ["deleted": 1], after: getItems)
        FakeZotero.change("CHANGED1", to: ["DOI": "10.1000/corrected"], after: getItems)
        _ = try await createItem(doi: "10.1000/corrected")

        for doi in ["10.1000/deleted", "10.1000/trashed", "10.1000/changed"] {
            let answer = try await createItem(doi: doi)
            XCTAssertTrue(answer.text.contains("Item created"), answer.text)
        }
        let corrected = try await createItem(doi: "10.1000/corrected")
        XCTAssertTrue(corrected.text.contains("already exists [key: CHANGED1]"), corrected.text)
    }

    // spectra-scenario: web-api-item-writes / An item with the DOI exists already / library changes while it is read
    func testTheListIsReadAgainWhenTheLibraryChangesInTheMeantime() async throws {
        let other: [String: Any] = ["itemType": "journalArticle", "title": "Other"]
        var library = manyPages(other, of: other)
        library["AAAA0100"] = ["itemType": "journalArticle", "title": "Old", "DOI": "10.1000/old"]
        FakeZotero.reset(library)
        // Everything behind the deleted item moves up by one place: the first item of the second page is then on the first one, which was read already.
        FakeZotero.change("AAAA0000", to: nil, after: getItems)

        let once = try await createItem(doi: "10.1000/old")

        XCTAssertTrue(once.text.contains("already exists [key: AAAA0100]"), once.text)

        test.remove()
        test = try await TestServer(local: [])
        FakeZotero.reset(library)
        for request in 1...20 { FakeZotero.change("CLIENT01", to: ["title": "\(request)"], after: getItems, occurrence: request) }
        assertRefused(try await createItem(doi: "10.1000/old"), saying: "10.1000/old", "nothing was created", "changed")
    }

    // spectra-scenario: web-api-item-writes / The check cannot be made / list of items
    func testNoItemIsCreatedWhenTheListCannotBeRead() async throws {
        for failure in [FakeZotero.Failure.status(500), .noAnswer(done: false), .incompleteList] {
            for tool in ["zotero_create_item", "zotero_add_item_by_doi"] {
                FakeZotero.reset(["OTHER001": ["itemType": "journalArticle", "title": "Other", "DOI": "10.1000/other"]])
                for request in 1...2 { FakeZotero.fail(getItems, occurrence: request, with: failure) }

                assertRefused(try await test.call(tool, ["title": "New", "doi": "10.1000/new"]), saying: "10.1000/new", "nothing was created")
            }
        }
    }

    // spectra-scenario: web-api-item-writes / The check cannot be made / item that may have the DOI
    func testNoItemIsCreatedWhenTheItemThatHasTheDOICannotBeRead() async throws {
        FakeZotero.reset(["OLDER001": ["itemType": "journalArticle", "title": "Old", "DOI": "10.1000/old"]])
        FakeZotero.fail("GET OLDER001", with: .status(500))

        assertRefused(try await createItem(doi: "10.1000/old"), saying: "10.1000/old", "nothing was created")
    }

    // spectra-scenario: web-api-item-writes / An item with the DOI exists already / two DOIs of one paper
    func testADOIThatIsAnotherNameOfOneInTheLibraryCreatesNothing() async throws {
        FakeZotero.reset(["OLDER001": ["itemType": "journalArticle", "title": "Old", "DOI": "10.1000/old"]])

        let answer = try await test.call("zotero_add_item_by_doi", ["doi": "10.1000/alias-of-old"])

        XCTAssertTrue(answer.text.contains("10.1000/old, which already exists [key: OLDER001]"), answer.text)
        XCTAssertEqual(FakeZotero.writes, [])
    }

    // spectra-scenario: web-api-item-writes / An item with the DOI exists already / short DOI
    func testAShortDOIIsFoundAndLookedUp() async throws {
        FakeZotero.reset(["SHORT001": ["itemType": "journalArticle", "title": "Short", "DOI": "10/Abc"]])

        let known = try await createItem(doi: "https://doi.org/10/abc")
        let new = try await test.call("zotero_add_item_by_doi", ["doi": "10/short-of-new"])
        let sameAgain = try await test.call("zotero_add_item_by_doi", ["doi": "10.1000/new"])

        XCTAssertTrue(known.text.contains("already exists [key: SHORT001]"), known.text)
        XCTAssertTrue(new.text.contains("Title of 10.1000/new"), new.text)
        XCTAssertTrue(sameAgain.text.contains("already exists"), sameAgain.text)
        XCTAssertEqual(FakeZotero.writes, [postItem])
    }

    // spectra-scenario: web-api-item-writes / An item with the DOI exists already / text that is not a DOI
    func testATextThatIsNotADOIIsNotCompared() async throws {
        test.remove()
        test = try await TestServer(local: [.init(key: "LOCAL001", fields: ["title": "Local", "DOI": "n/a"])])
        FakeZotero.reset(["OLDER001": ["itemType": "journalArticle", "title": "Old", "DOI": "n/a"]])

        let created = try await createItem(doi: "n/a")
        let list = try await importList(["source": "dois", "dois": ["n/a"]], dryRun: true)

        XCTAssertTrue(created.text.contains("Item created"), created.text)
        XCTAssertEqual(FakeZotero.reads.fromServer, 0)
        XCTAssertTrue(list.contains("Already in Zotero: 0"), list)
    }

    // spectra-scenario: web-api-item-writes / An item with the DOI exists already / two checks at the same time
    func testAnOlderListDoesNotReplaceANewerOne() async {
        let index = DOIIndex()
        await index.add([("CHANGED1", ["10.1000/new"])], to: "library", version: 8)

        await index.add([("CHANGED1", ["10.1000/old"])], to: "library", version: 7)

        let (new, old, version) = await (index.keys(of: "library", with: "10.1000/new"), index.keys(of: "library", with: "10.1000/old"), index.version(of: "library"))
        XCTAssertEqual(new, ["CHANGED1"])
        XCTAssertEqual(old, [])
        XCTAssertEqual(version, 8)
    }

    // MARK: - Import of a list

    private func importList(_ arguments: [String: Value], dryRun: Bool) async throws -> String {
        try await test.call("import_publications_to_zotero", arguments.merging(["dry_run": .bool(dryRun)]) { $1 }).text
    }

    private let references: Value = [["title": "Old", "doi": "10.1000/old"], ["title": "New", "doi": "10.1000/new"]]

    // spectra-scenario: web-api-item-writes / An item with the DOI exists already / import of a list
    func testAnImportSkipsWhatOnlyTheServerHas() async throws {
        for source: [String: Value] in [
            ["source": "dois", "dois": ["10.1000/old", "10.1000/new"]],
            ["source": "references", "references": references],
            ["source": "cv", "author_name": "Ada Lovelace", "references": references],
        ] {
            test.remove()
            test = try await TestServer(local: [])
            FakeZotero.reset(["OLDER001": ["itemType": "journalArticle", "title": "Old", "DOI": "10.1000/OLD"]])

            let text = try await importList(source, dryRun: false)

            XCTAssertTrue(text.contains("DOI 10.1000/old already exists [key: OLDER001]"), text)
            XCTAssertTrue(text.contains("Title of 10.1000/new"), text)
            XCTAssertFalse(text.contains("could not be checked"), text)
            XCTAssertEqual(FakeZotero.writes, [postItem])
        }
    }

    // spectra-scenario: web-api-item-writes / An item with the DOI exists already / one DOI twice in a list
    func testAListWithTheSameDOIInTwoSpellingsAddsOneItem() async throws {
        FakeZotero.reset([:])

        let text = try await importList(["source": "dois", "dois": ["10.1000/new", "https://doi.org/10.1000/NEW", "http://dx.doi.org/10.1000/new"]], dryRun: false)

        XCTAssertTrue(text.contains("Total DOIs: 2"), text)
        XCTAssertTrue(text.contains("DOI http://dx.doi.org/10.1000/new already exists"), text)
        XCTAssertTrue(text.contains("Title of 10.1000/new"), text)
        XCTAssertEqual(FakeZotero.writes, [postItem])
    }

    // spectra-scenario: web-api-item-writes / An item with the DOI exists already / local copy in the trash or in a group
    func testALocalCopyInTheTrashOrInAGroupDoesNotCount() async throws {
        test.remove()
        test = try await TestServer(local: [
            .init(key: "TRASH001", fields: ["title": "Trashed", "DOI": "10.1000/trashed"]),
            .init(key: "GROUP001", fields: ["title": "Of a group", "DOI": "10.1000/group"]),
            .init(key: "BOOK0001", fields: ["title": "Book", "extra": "DOI: 10.1000/book"]),
        ])
        test.changeLocally("INSERT INTO deletedItems VALUES (1, '2024-01-01'); UPDATE items SET libraryID = 2 WHERE key = 'GROUP001'")
        FakeZotero.reset([:])

        let byDOI = try await importList(["source": "dois", "dois": ["10.1000/trashed", "10.1000/group", "10.1000/book"]], dryRun: false)
        let byTitle = try await importList(["source": "references", "references": [["title": "Trashed"], ["title": "Of a group"], ["title": "book"]]], dryRun: true)

        XCTAssertTrue(byDOI.contains("Already in Zotero: 1 (will skip)"), byDOI)
        XCTAssertEqual(FakeZotero.writes, [postItem, postItem])
        XCTAssertTrue(byTitle.contains("Already in Zotero: 1 (will skip)"), byTitle)
        XCTAssertTrue(byTitle.contains("To import from metadata: 2"), byTitle)
    }

    // spectra-scenario: web-api-item-writes / The check cannot be made / server during an import
    func testAnImportAsksOnlyOnceAServerThatDoesNotAnswer() async throws {
        let three: Value = [["title": "A", "doi": "10.1000/a"], ["title": "B", "doi": "10.1000/b"], ["title": "C", "doi": "10.1000/c"]]
        for source: [String: Value] in [
            ["source": "dois", "dois": ["10.1000/a", "10.1000/b", "10.1000/c"]],
            ["source": "references", "references": three],
            ["source": "cv", "author_name": "Ada Lovelace", "references": three],
        ] {
            FakeZotero.reset([:])
            FakeZotero.fail(getItems, with: .status(500))

            let answer = try await test.call("import_publications_to_zotero", source.merging(["dry_run": false]) { $1 })

            for doi in ["10.1000/a", "10.1000/b", "10.1000/c"] {
                XCTAssertTrue(answer.text.contains("Could not check whether an item with DOI \(doi) exists already, so nothing was created"), answer.text)
            }
            XCTAssertTrue(answer.text.contains("Failed: 3"), answer.text)
            XCTAssertFalse(answer.isError, answer.text)
            XCTAssertEqual(FakeZotero.reads.fromServer, 1)
            XCTAssertEqual(FakeZotero.writes, [])
        }
    }

    // spectra-scenario: web-api-item-writes / The check cannot be made / local database during an import
    func testAnImportSaysWhatTheLocalDatabaseCouldNotAnswer() async throws {
        test.remove()
        test = try await TestServer(local: [.init(key: "OLDER001", fields: ["title": "Old", "DOI": "10.1000/old"])])
        let sources: [[String: Value]] = [
            ["source": "dois", "dois": ["10.1000/old", "10.1000/new"]],
            ["source": "references", "references": references],
            ["source": "cv", "author_name": "Ada Lovelace", "references": references],
        ]
        FakeZotero.reset([:])
        for source in sources {
            let text = try await importList(source, dryRun: true)
            XCTAssertTrue(text.contains("Already in Zotero: 1 (will skip)"), text)
            let skipped = text.components(separatedBy: "\n").filter { $0.hasPrefix("  ✓ ") }
            XCTAssertEqual(skipped.count, 1, text)
            XCTAssertTrue(skipped.first?.contains("10.1000/old") ?? false, text)
            XCTAssertFalse(text.contains("could not be checked"), text)
        }
        var zotero: OpaquePointer?
        defer { sqlite3_close(zotero) }
        XCTAssertEqual(sqlite3_open(test.folder.appendingPathComponent("zotero.sqlite").path, &zotero), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(zotero, "BEGIN EXCLUSIVE", nil, nil, nil), SQLITE_OK)

        for source in sources {
            let text = try await importList(source, dryRun: true)
            XCTAssertTrue(text.contains("2 references could not be checked in the Zotero database on this computer"), text)
            XCTAssertTrue(text.contains("locked"), text)
        }
        XCTAssertEqual(FakeZotero.writes, [])
    }

    // spectra-scenario: web-api-item-writes / An item with the DOI exists already / reference without a DOI
    func testAReferenceWithoutADOIIsFoundByItsTitle() async throws {
        test.remove()
        test = try await TestServer(local: [
            .init(key: "OTHER001", fields: ["title": "Notes on engines"]),
            .init(key: "OTHER002", fields: ["title": "More on engines"]),
            .init(key: "OLDER001", fields: ["title": "On Engines "]),
        ])

        FakeZotero.reset([:])
        let titles: Value = [["title": "on engines", "authors": ["Ada Lovelace"]], ["title": "Engines", "authors": ["Ada Lovelace"]]]
        let sources: [[String: Value]] = [["source": "references", "references": titles], ["source": "cv", "author_name": "Ada Lovelace", "references": titles]]

        for source in sources {
            let text = try await importList(source, dryRun: true)
            XCTAssertTrue(text.contains("Already in Zotero: 1 (will skip)"), text)
            XCTAssertTrue(text.contains("1. Engines"), text)
            XCTAssertTrue(text.contains("--- Already in Zotero (skipping) ---\n  ✓ on engines (an item has the same title)\n"), text)
            XCTAssertFalse(text.contains("could not be checked"), text)
        }

        var zotero: OpaquePointer?
        defer { sqlite3_close(zotero) }
        XCTAssertEqual(sqlite3_open(test.folder.appendingPathComponent("zotero.sqlite").path, &zotero), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(zotero, "BEGIN EXCLUSIVE", nil, nil, nil), SQLITE_OK)
        for source in sources {
            let text = try await importList(source, dryRun: true)
            XCTAssertTrue(text.contains("2 references could not be checked"), text)
        }
    }
}
