import CheMCPKit
import XCTest
@testable import CheZoteroMCPCore

/// What a merge does with the content of the duplicates (issues #10 and #13): it is on the kept item afterwards, or the
/// result lists it, or the merge stops before its first write.
final class MergeContentTests: XCTestCase {
    private var test: TestServer!

    override func setUp() async throws {
        test = try await TestServer(local: [])
    }

    override func tearDown() {
        test?.remove()
        super.tearDown()
    }

    private typealias Content = [String: Any]
    nonisolated(unsafe) private static let ada: Content = ["creatorType": "author", "firstName": "Ada", "lastName": "Lovelace"]
    nonisolated(unsafe) private static let team: Content = ["creatorType": "editor", "name": "Royal Society"]

    private func item(_ content: Content, type: String = "journalArticle") -> Content {
        ["itemType": type, "title": "A", "tags": [Content](), "collections": [String]()].merging(content) { $1 }
    }

    /// Merges the duplicates `DUPL0001`, `DUPL0002` and so on into `KEEP0001`.
    private func merge(_ duplicates: [Content], into kept: Content, dropping: [Value]? = nil, allowing: Value? = nil) async throws -> (text: String, isError: Bool) {
        var items = ["KEEP0001": kept]
        for (index, duplicate) in duplicates.enumerated() { items["DUPL000\(index + 1)"] = duplicate }
        FakeZotero.reset(items)
        return try await mergeAgain(dropping: dropping, allowing: allowing)
    }

    private func mergeAgain(dropping: [Value]? = nil, allowing: Value? = nil) async throws -> (text: String, isError: Bool) {
        let duplicates = ["DUPL0001", "DUPL0002"].filter { FakeZotero.item($0) != nil }
        var arguments: [String: Value] = ["action": "merge", "keep_key": "KEEP0001", "delete_keys": .array(duplicates.map { .string($0) })]
        if let dropping { arguments["drop_fields"] = .array(dropping) }
        if let allowing { arguments["allow_my_publications"] = allowing }
        return try await test.call("zotero_find_duplicates", arguments)
    }

    private func kept(_ field: String) -> NSObject? { FakeZotero.item("KEEP0001")?.data[field] as? NSObject }

    private func assertMerged(_ answer: (text: String, isError: Bool), line: UInt = #line) {
        XCTAssertFalse(answer.isError, answer.text, line: line)
        XCTAssertNil(FakeZotero.item("DUPL0001"), line: line)
        XCTAssertNil(FakeZotero.item("DUPL0002"), line: line)
    }

    private func assertRefused(_ answer: (text: String, isError: Bool), saying words: [String], line: UInt = #line) {
        XCTAssertTrue(answer.isError, answer.text, line: line)
        for word in words + ["Nothing was changed"] { XCTAssertTrue(answer.text.contains(word), "\(word) is not in: \(answer.text)", line: line) }
        XCTAssertEqual(FakeZotero.writes, [], line: line)
        XCTAssertNotNil(FakeZotero.item("DUPL0001"), line: line)
    }

    // MARK: - Content that the kept item does not have

    // spectra-scenario: web-api-item-writes / The kept item lacks something / authors, extra, language and relations
    func testEveryFieldThatTheKeptItemLacksIsFilled() async throws {
        let related = ["dc:relation": "http://zotero.org/users/1/items/OTHR0001"]
        let answer = try await merge([item([
            "creators": [Self.ada, Self.team], "extra": "Citation Key: lovelace1843", "language": "en", "shortTitle": "Short",
            "relations": related,
        ])], into: item(["date": "1843"]))

        assertMerged(answer)
        XCTAssertEqual(kept("creators"), [Self.ada, Self.team] as NSArray)
        XCTAssertEqual(kept("extra"), "Citation Key: lovelace1843" as NSString)
        XCTAssertEqual(kept("language"), "en" as NSString)
        XCTAssertEqual(kept("shortTitle"), "Short" as NSString)
        XCTAssertEqual(kept("relations"), ["dc:relation": ["http://zotero.org/users/1/items/OTHR0001"]] as NSDictionary)
        XCTAssertEqual(kept("date"), "1843" as NSString)
        XCTAssertTrue(answer.text.contains("creators, extra, language, relations, shortTitle"), answer.text)
        XCTAssertEqual(FakeZotero.writes.filter { $0 == "PATCH KEEP0001" }.count, 1)
    }

    // spectra-scenario: web-api-item-writes / The kept item lacks something / first duplicate that has a value
    func testTheFirstDuplicateWithAValueFillsAField() async throws {
        let answer = try await merge([item([:]), item(["creators": [Self.team], "language": "de"])], into: item([:]))

        assertMerged(answer)
        XCTAssertEqual(kept("creators"), [Self.team] as NSArray)

        let both = try await merge([item(["language": "en"]), item(["language": "de"])], into: item([:]))
        assertMerged(both)
        XCTAssertEqual(kept("language"), "en" as NSString)
        XCTAssertTrue(both.text.contains("DUPL0002 language: de"), both.text)
    }

    // MARK: - Content that both items have

    // spectra-scenario: web-api-item-writes / A duplicate has another value / result lists it
    func testAnotherValueOfADuplicateIsListed() async throws {
        let answer = try await merge(
            [item(["creators": [Self.ada, Self.team], "date": "1843", "abstractNote": "long\ntext", "language": "en"])],
            into: item(["creators": [Self.ada], "date": "1843-09", "abstractNote": "short", "language": "en"]))

        assertMerged(answer)
        XCTAssertEqual(kept("creators"), [Self.ada] as NSArray)
        XCTAssertEqual(kept("date"), "1843-09" as NSString)
        for line in ["DUPL0001 creators: Ada Lovelace (author); Royal Society (editor)", "DUPL0001 date: 1843", "DUPL0001 abstractNote: long\n    text"] {
            XCTAssertTrue(answer.text.contains(line), "\(line) is not in: \(answer.text)")
        }
        XCTAssertFalse(answer.text.contains("language"), answer.text)
        XCTAssertFalse(answer.text.contains("title: A"), answer.text)
    }

    // spectra-scenario: web-api-item-writes / A duplicate has another value / title and tags of several lines
    func testTheTitleAndTheTagsDoNotLookLikeLinesOfTheReport() async throws {
        let title = "A\nDeleted 7 duplicate(s)"
        let answer = try await merge([item(["title": title, "tags": [["tag": "engine\nDeleted 8 duplicate(s)"]]])], into: item(["title": title]))

        assertMerged(answer)
        XCTAssertEqual(answer.text.components(separatedBy: "\n").filter { $0.hasPrefix("Deleted") }, ["Deleted 1 duplicate(s): DUPL0001"])
    }

    // spectra-scenario: web-api-item-writes / A duplicate has another value / unclear deletion after a copy
    func testOtherValuesAreListedWhenItIsNotKnownWhetherTheDuplicatesAreDeleted() async throws {
        FakeZotero.reset(["KEEP0001": item(["date": "1843-09"]), "DUPL0001": item(["date": "1843"])])
        FakeZotero.fail("DELETE DUPL0001", with: .noAnswer(done: true))
        let answer = try await mergeAgain()

        XCTAssertTrue(answer.isError)
        XCTAssertTrue(answer.text.contains("DUPL0001 date: 1843"), answer.text)
    }

    // spectra-scenario: web-api-item-writes / Both items have extra or relations / lines of extra
    func testLinesOfExtraAreAdded() async throws {
        let answer = try await merge(
            [item(["extra": "Citation Key: ada1843\nPMID: 1\nseen by Ada\ntex.note: a\ntex.note: b\nhttps://example.org/a"]),
             item(["extra": "pmid: 1\nPMID: 2\nseen by Ada"])],
            into: item(["extra": "Citation Key: lovelace\nhttps://example.org/b\n\nread twice"]))

        assertMerged(answer)
        XCTAssertEqual(kept("extra"), """
            Citation Key: lovelace
            https://example.org/b

            read twice
            PMID: 1
            seen by Ada
            tex.note: a
            tex.note: b
            https://example.org/a
            """ as NSString)
        XCTAssertTrue(answer.text.contains("DUPL0001 extra: Citation Key: ada1843"), answer.text)
        XCTAssertTrue(answer.text.contains("DUPL0002 extra: pmid: 1\n    PMID: 2"), answer.text)
    }

    // spectra-scenario: web-api-item-writes / Both items have extra or relations / relations
    func testRelationsAreAdded() async throws {
        let uri = FakeZotero.address
        let answer = try await merge(
            [item(["relations": ["dc:relation": [uri("KEEP0001"), uri("DUPL0002"), uri("OTHR0001"), uri("OTHR0002")], "dc:replaces": uri("OLDR0001")]]),
             item(["relations": ["dc:relation": uri("DUPL0001")]])],
            into: item(["relations": ["dc:relation": uri("OTHR0001"), "owl:sameAs": "http://zotero.org/groups/7/items/SAME0001"]]))

        assertMerged(answer)
        XCTAssertEqual(kept("relations"), [
            "dc:relation": [uri("OTHR0001"), uri("OTHR0002")], "dc:replaces": [uri("OLDR0001")],
            "owl:sameAs": ["http://zotero.org/groups/7/items/SAME0001"],
        ] as NSDictionary)
    }

    // spectra-scenario: web-api-item-writes / Both items have extra or relations / relation to a note of a duplicate
    func testARelationToANoteOfADuplicateDoesNotStopTheMerge() async throws {
        let note: Content = ["itemType": "note", "note": "<p>read this</p>", "parentItem": "DUPL0002", "tags": [Content]()]
        func prepare() {
            FakeZotero.reset(["KEEP0001": item([:]), "DUPL0001": item(["relations": ["dc:relation": FakeZotero.address("NOTE0001")]]),
                              "DUPL0002": item([:]), "NOTE0001": note])
        }
        prepare()
        assertMerged(try await mergeAgain())
        XCTAssertEqual(kept("relations"), ["dc:relation": [FakeZotero.address("NOTE0001")]] as NSDictionary)
        XCTAssertEqual(FakeZotero.children("KEEP0001"), ["NOTE0001"])

        // A change of the note itself still stops it.
        prepare()
        FakeZotero.change("NOTE0001", to: ["note": "<p>newer</p>"], after: "PATCH KEEP0001")
        let changed = try await mergeAgain()
        XCTAssertTrue(changed.isError)
        XCTAssertTrue(changed.text.contains("another client changed item NOTE0001"), changed.text)
        XCTAssertEqual(FakeZotero.children("DUPL0002"), ["NOTE0001"])

        prepare()
        FakeZotero.fail("GET NOTE0001", with: .status(500))
        let unread = try await mergeAgain()
        XCTAssertTrue(unread.isError)
        for words in ["reading NOTE0001 again", "Not confirmed as moved: NOTE0001", "Nothing was deleted"] {
            XCTAssertTrue(unread.text.contains(words), "\(words) is not in: \(unread.text)")
        }
        XCTAssertFalse(unread.text.contains("not known whether"), unread.text)
        XCTAssertEqual(FakeZotero.writes, ["PATCH KEEP0001"])
    }

    // MARK: - Content that the kept item cannot have

    nonisolated(unsafe) private static let paper: Content = ["proceedingsTitle": "Proceedings", "ISBN": "9780306406157", "language": "en"]

    // spectra-scenario: web-api-item-writes / The kept item cannot have a field / another type of item
    func testAMergeStopsWhenTheKeptItemCannotHaveAField() async throws {
        let answer = try await merge([item(Self.paper, type: "conferencePaper")], into: item([:]))

        assertRefused(answer, saying: ["DUPL0001 ISBN: 9780306406157", "DUPL0001 proceedingsTitle: Proceedings", #"["ISBN", "proceedingsTitle"]"#])
        XCTAssertFalse(answer.text.contains("language"), answer.text)
        XCTAssertFalse(answer.text.contains("conferenceName"), answer.text)
    }

    // spectra-scenario: web-api-item-writes / The kept item cannot have a field / caller leaves the fields out
    func testAMergeLeavesOutTheFieldsThatTheCallerNames() async throws {
        let answer = try await merge([item(Self.paper, type: "conferencePaper")], into: item([:]), dropping: ["ISBN", "proceedingsTitle"])

        assertMerged(answer)
        XCTAssertEqual(kept("language"), "en" as NSString)
        XCTAssertNil(kept("ISBN"))
        XCTAssertTrue(answer.text.contains("DUPL0001 ISBN: 9780306406157"), answer.text)
        XCTAssertTrue(answer.text.contains("DUPL0001 proceedingsTitle: Proceedings"), answer.text)
    }

    // spectra-scenario: web-api-item-writes / The kept item cannot have a field / only some of the fields are named
    func testAMergeStopsWhenTheCallerNamesOnlySomeFields() async throws {
        let answer = try await merge([item(Self.paper, type: "conferencePaper")], into: item([:]), dropping: ["ISBN"])
        assertRefused(answer, saying: ["DUPL0001 proceedingsTitle: Proceedings", #"["ISBN", "proceedingsTitle"]"#])
    }

    // spectra-scenario: web-api-item-writes / The kept item cannot have a field / creator type
    func testCreatorsThatTheKeptItemCannotHaveStopTheMerge() async throws {
        let babbage: Content = ["creatorType": "seriesEditor", "lastName": "Babbage", "firstName": "Charles"]
        let cases: [(duplicate: Content, kept: Content, name: String, types: String)] = [
            (item(["creators": [babbage]], type: "conferencePaper"), item([:]), "Charles Babbage (seriesEditor)", "author, contributor, editor"),
            // The server would store the author as a presenter
            (item(["creators": [Self.ada]]), item([:], type: "presentation"), "Ada Lovelace (author)", "contributor, presenter"),
        ]
        for (duplicate, kept, name, types) in cases {
            let answer = try await merge([duplicate], into: kept)
            assertRefused(answer, saying: ["- DUPL0001 creators: \(name)", "can have these creator types: \(types)", #"drop_fields: ["creators"]"#])

            let without = try await mergeAgain(dropping: ["creators"])
            assertMerged(without)
            XCTAssertTrue(without.text.contains("DUPL0001 creators: \(name)"), without.text)
        }
    }

    // spectra-scenario: web-api-item-writes / The kept item cannot have a field / creators of another duplicate
    func testAStoppedMergeListsEverythingThatDropFieldsWouldLose() async throws {
        let contributor: Content = ["creatorType": "contributor", "name": "Royal Society"]
        let answer = try await merge(
            [item(["creators": [Self.ada], "date": "1843"]), item(["creators": [contributor], "language": "en"])],
            into: item(["date": "1843-09"], type: "presentation"))

        assertRefused(answer, saying: [#"drop_fields: ["creators"]"#])
        let parts = answer.text.components(separatedBy: "also does not take over")
        XCTAssertTrue(parts[0].contains("- DUPL0001 creators: Ada Lovelace (author)"), answer.text)
        let others = try XCTUnwrap(parts.dropFirst().first, answer.text).components(separatedBy: "\n").filter { $0.hasPrefix("- ") }
        XCTAssertEqual(others, ["- DUPL0002 creators: Royal Society (contributor)", "- DUPL0001 date: 1843"], answer.text)

        // The proposed merge loses these values and no others.
        let without = try await mergeAgain(dropping: ["creators"])
        assertMerged(without)
        let lost = without.text.components(separatedBy: "\n").filter { $0.hasPrefix("- ") }
        XCTAssertEqual(Set(lost), Set(others + ["- DUPL0001 creators: Ada Lovelace (author)"]))
        XCTAssertEqual(kept("language"), "en" as NSString)
    }

    // spectra-scenario: web-api-item-writes / The kept item cannot have a field / creators that it can have
    func testCreatorsThatAnotherTypeOfItemCanHaveAreTakenOver() async throws {
        let editor: Content = ["creatorType": "contributor", "name": "Royal Society"]
        assertMerged(try await merge([item(["creators": [editor]])], into: item([:], type: "presentation")))
        XCTAssertEqual(kept("creators"), [editor] as NSArray)

        FakeZotero.reset(["KEEP0001": item([:], type: "presentation"), "DUPL0001": item(["creators": [editor]])])
        FakeZotero.fail("GET /itemTypeCreatorTypes", with: .status(500))
        assertRefused(try await mergeAgain(), saying: ["creator types of presentation"])

        // Items of one type can have the same creators, so there is nothing to ask.
        FakeZotero.reset(["KEEP0001": item([:]), "DUPL0001": item(["creators": [Self.ada]])])
        FakeZotero.fail("GET /itemTypeCreatorTypes", with: .status(500))
        assertMerged(try await mergeAgain())
    }

    // spectra-scenario: web-api-item-writes / The kept item cannot have a field / refused write
    func testARefusedWriteListsTheValuesOfTheDuplicates() async throws {
        FakeZotero.reset([
            "KEEP0001": item(["extra": "Citation Key: a"]),
            "DUPL0001": item(["language": "en", "extra": "PMID: 1", "relations": ["dc:relation": FakeZotero.address("OTHR0001")]]),
            "DUPL0002": item(["language": "de"]),
        ])
        FakeZotero.fail("PATCH KEEP0001", with: .status(400))
        let answer = try await mergeAgain()

        XCTAssertTrue(answer.isError)
        for words in ["Nothing was deleted", "tried to write these fields of KEEP0001: extra, language, relations", "- DUPL0001 language: en",
                      "- DUPL0002 language: de", "- DUPL0001 extra: PMID: 1", "- DUPL0001 relations: ", FakeZotero.address("OTHR0001"), "drop_fields"] {
            XCTAssertTrue(answer.text.contains(words), "\(words) is not in: \(answer.text)")
        }
        // Nothing was written, so the kept item has no value of its own that stays.
        XCTAssertFalse(answer.text.contains("keeps what it has"), answer.text)

        FakeZotero.reset(["KEEP0001": item([:]), "DUPL0001": item(["tags": [["tag": "engine"]]])])
        FakeZotero.fail("PATCH KEEP0001", with: .status(400))
        let onlyTags = try await mergeAgain()
        XCTAssertTrue(onlyTags.isError)
        XCTAssertFalse(onlyTags.text.contains("tried to write"), onlyTags.text)
        XCTAssertFalse(onlyTags.text.contains("drop_fields"), onlyTags.text)
    }

    // spectra-scenario: web-api-item-writes / The kept item cannot have a field / name that no duplicate has
    func testDropFieldsWithAnotherNameIsRefused() async throws {
        for name in ["isbn", "key", "version", "itemType"] {
            assertRefused(try await merge([item([:])], into: item([:]), dropping: [.string(name)]), saying: ["drop_fields", name])
        }
        assertRefused(try await merge([item([:])], into: item([:]), dropping: [7]), saying: ["drop_fields"])
        assertRefused(try await merge([item(["language": "en"])], into: item([:]), dropping: ["language", 7]), saying: ["drop_fields"])
    }

    // MARK: - Something in My Publications, which is public

    private static func note(below parent: String) -> Content {
        ["itemType": "note", "note": "<p>private</p>", "parentItem": parent, "tags": [Content]()]
    }

    private static func file(below parent: String, type: String = "application/pdf") -> Content {
        ["itemType": "attachment", "linkMode": "imported_file", "contentType": type, "parentItem": parent, "tags": [Content]()]
    }

    /// A kept item and two duplicates, with everything that can be below an item.
    private func family() -> [String: Content] {
        ["KEEP0001": item([:]), "KEEPN001": Self.note(below: "KEEP0001"), "KEEPF001": Self.file(below: "KEEP0001"),
         "KEEPJ001": Self.file(below: "KEEPN001", type: "image/png"),
         "DUPL0001": item(["language": "en"]), "DUPLN001": Self.note(below: "DUPL0001"), "DUPLJ001": Self.file(below: "DUPLN001", type: "image/png"),
         "DUPL0002": item(["tags": [["tag": "mine"]]]), "DUPLF002": Self.file(below: "DUPL0002"), "DUPLZ002": Self.file(below: "DUPL0002", type: "application/zip"),
         "DUPLA002": ["itemType": "annotation", "annotationText": "private", "parentItem": "DUPLF002", "tags": [Content]()]]
    }

    // spectra-scenario: web-api-item-writes / Something is in My Publications / every place
    func testAMergeStopsWhereverSomethingIsInMyPublications() async throws {
        let marks: [Any] = [true, "yes", NSNull(), 0, 1, ["true"]]
        for key in family().keys.sorted() {
            for (index, mark) in marks.enumerated() {
                for inTrash in [false, true] where !(inTrash && key == "KEEP0001") {
                    var items = family()
                    items[key]?["inPublications"] = mark
                    if inTrash { items[key]?["deleted"] = 1 }
                    FakeZotero.reset(items)
                    let answer = try await mergeAgain()

                    assertRefused(answer, saying: [
                        "- \(key) (\(items[key]!["itemType"]!)), ", "- DUPL0001 language: en\n", "- DUPL0002 tags: mine\n",
                        "- DUPLN001 (note) of DUPL0001\n", "- DUPLF002 (attachment) of DUPL0002\n", "allow_my_publications: true", "zotero_set_in_my_publications",
                    ])
                    let listed = try XCTUnwrap(answer.text.components(separatedBy: "no clear answer about that:\n").last).components(separatedBy: "\nThe merge would write")[0]
                    XCTAssertEqual(listed.components(separatedBy: "\n").count, 1, "Only what is in My Publications is listed: \(listed)")
                    XCTAssertEqual(listed.hasSuffix("no clear answer"), index > 0, listed)
                    XCTAssertEqual(listed.contains("in the trash"), inTrash, listed)
                    XCTAssertTrue(answer.text.contains("everything that KEEP0001 has after the merge, what it has now included"), answer.text)
                    XCTAssertFalse(answer.text.contains("does not show others"), "No collection and no related item is listed: \(answer.text)")
                    // A duplicate leaves My Publications because it is deleted.
                    let isDuplicate = ["DUPL0001", "DUPL0002"].contains(key)
                    XCTAssertEqual(answer.text.contains("not in My Publications any more afterwards: \(key).\nKEEP0001 does not take their place"), isDuplicate, answer.text)
                    XCTAssertEqual(answer.text.contains("any more afterwards"), isDuplicate, answer.text)

                    // The user agreed, so nothing asks again.
                    assertMerged(try await mergeAgain(allowing: true))
                    XCTAssertEqual(kept("language"), "en" as NSString)
                }
            }
        }
    }

    // spectra-scenario: web-api-item-writes / Something is in My Publications / nothing is there
    func testAMergeWithoutMyPublicationsAsksNothing() async throws {
        for allowing: Value? in [nil, .null, false, true] {
            for mark: Any? in [nil, false] {
                FakeZotero.reset(family().mapValues { item in
                    var item = item
                    item["inPublications"] = mark
                    return item
                })
                let answer = try await mergeAgain(allowing: allowing)
                assertMerged(answer)
                XCTAssertFalse(answer.text.contains("ublications"), answer.text)
                XCTAssertEqual(kept("language"), "en" as NSString)
                XCTAssertEqual(FakeZotero.children("KEEP0001"), ["KEEPN001", "KEEPF001", "DUPLN001", "DUPLF002", "DUPLZ002"])
            }
        }
    }

    // spectra-scenario: web-api-item-writes / Something is in My Publications / nothing to write
    func testAMergeThatWritesNothingStopsToo() async throws {
        let answer = try await merge([item([:])], into: item(["inPublications": true]))
        assertRefused(answer, saying: ["- KEEP0001 (journalArticle), the item to keep\n"])
        XCTAssertFalse(answer.text.contains("The merge would"), answer.text)
        assertRefused(try await merge([item([:])], into: item(["inPublications": true]), allowing: false), saying: ["KEEP0001"])
    }

    // spectra-scenario: web-api-item-writes / Something is in My Publications / every field
    func testEveryFieldThatTheMergeWouldWriteIsListed() async throws {
        for type in ["journalArticle", "conferencePaper", "presentation"] {
            // A field that Zotero may add some day counts like the others.
            let fields = FakeZotero.fields(of: type).union(["fieldOfTomorrow"])
            var content: Content = Dictionary(uniqueKeysWithValues: fields.map { ($0, "private \($0)" as Any) })
            content["creators"] = [["creatorType": "contributor", "firstName": "Ada", "lastName": "Lovelace"]]
            content["relations"] = ["dc:relation": "http://zotero.org/users/1/items/OTHR0001"]
            content["tags"] = [["tag": "mine"], ["tag": "automatic", "type": 1]]
            content["collections"] = ["AAAA1111"]
            let published = item(["title": "", "inPublications": true], type: type)

            assertRefused(try await merge([item(content, type: type)], into: published), saying: [
                "\n- DUPL0001 creators: Ada Lovelace (contributor)\n", "\n- DUPL0001 tags: mine, automatic\n", "\n- DUPL0001 collections: [\"AAAA1111\"]\n",
                "\n- DUPL0001 relations: {\"dc:relation\":[\"http://zotero.org/users/1/items/OTHR0001\"]}\n",
                "\nZotero does not show others the collections and the related items.\n",
            ] + fields.map { "\n- DUPL0001 \($0): private \($0)\n" })

            // Everything is left out, and the kept item stays as it was.
            let names = fields.union(["creators", "relations", "tags", "collections"])
            let without = try await mergeAgain(dropping: names.sorted().map { .string($0) }, allowing: true)
            assertMerged(without)
            XCTAssertEqual(FakeZotero.item("KEEP0001")?.data as NSDictionary?, published as NSDictionary)
            for name in names { XCTAssertTrue(without.text.contains("\n- DUPL0001 \(name): "), "\(type) \(name) is not in: \(without.text)") }
        }
    }

    // spectra-scenario: web-api-item-writes / Something is in My Publications / taken out of My Publications
    func testAMergeGoesOnWhenEverythingIsTakenOutOfMyPublications() async throws {
        var items = family()
        for key in ["KEEP0001", "KEEPF001", "DUPLN001"] { items[key]?["inPublications"] = true }
        FakeZotero.reset(items)
        for key in ["KEEP0001", "KEEPF001", "DUPLN001"] {
            let answer = try await mergeAgain()
            assertRefusedAgain(answer, naming: key)
            let change = try await test.call("zotero_set_in_my_publications", ["item_key": .string(key), "in_publications": false])
            XCTAssertFalse(change.isError, change.text)
        }
        assertMerged(try await mergeAgain())
        XCTAssertEqual(kept("language"), "en" as NSString)
    }

    private func assertRefusedAgain(_ answer: (text: String, isError: Bool), naming key: String, line: UInt = #line) {
        XCTAssertTrue(answer.isError, answer.text, line: line)
        XCTAssertTrue(answer.text.contains("- \(key) ("), answer.text, line: line)
        XCTAssertNotNil(FakeZotero.item("DUPL0001"), line: line)
    }

    // spectra-scenario: web-api-item-writes / Something is in My Publications / what the merge changes
    func testAMergeDoesNotChangeWhatIsInMyPublications() async throws {
        var items = family()
        for key in ["DUPL0001", "DUPLN001"] { items[key]?["inPublications"] = true }
        FakeZotero.reset(items)

        let answer = try await mergeAgain(allowing: true)

        assertMerged(answer)
        XCTAssertTrue(answer.text.contains("The kept item keeps what it has in these fields. The duplicates had:\n- DUPL0001 inPublications: true"), answer.text)
        XCTAssertNil(kept("inPublications"))
        for (key, parent) in ["DUPLN001": "KEEP0001", "DUPLF002": "KEEP0001", "DUPLJ001": "DUPLN001", "KEEPN001": "KEEP0001"] {
            XCTAssertEqual(FakeZotero.item(key)?.data as NSDictionary?, items[key]!.merging(["parentItem": parent]) { $1 } as NSDictionary, key)
        }
        let stopped = try await merge([item(["inPublications": true])], into: item(["inPublications": true]))
        assertRefused(stopped, saying: ["any more afterwards: DUPL0001.\n"])
        XCTAssertFalse(stopped.text.contains("does not take their place"), "The kept item is there already: \(stopped.text)")
        let both = try await mergeAgain(allowing: true)
        assertMerged(both)
        XCTAssertEqual(kept("inPublications"), true as NSNumber)
        XCTAssertFalse(both.text.contains("inPublications"), both.text)
    }

    // spectra-scenario: web-api-item-writes / Something is in My Publications / a value without a place
    func testBothQuestionsAreAskedAtOnce() async throws {
        let answer = try await merge([item(["ISBN": "978-3", "shortTitle": "Draft"], type: "conferencePaper")], into: item(["inPublications": true]))

        assertRefused(answer, saying: ["so they would be lost:\n- DUPL0001 ISBN: 978-3\n", #"drop_fields: ["ISBN"]"#,
                                       "to KEEP0001:\n- DUPL0001 shortTitle: Draft\n", "allow_my_publications: true"])
        XCTAssertFalse(answer.text.contains("such as extra"), "The advice could publish the value: \(answer.text)")

        let onlyFirst = try await mergeAgain(dropping: ["ISBN"])
        assertRefused(onlyFirst, saying: ["allow_my_publications: true"])
        XCTAssertFalse(onlyFirst.text.contains("would be lost:"), onlyFirst.text)
        let onlySecond = try await mergeAgain(allowing: true)
        assertRefused(onlySecond, saying: [#"drop_fields: ["ISBN"]"#])
        XCTAssertFalse(onlySecond.text.contains("allow_my_publications"), onlySecond.text)
        XCTAssertFalse(onlySecond.text.contains("such as extra"), onlySecond.text)
        assertMerged(try await mergeAgain(dropping: ["ISBN"], allowing: true))
        XCTAssertEqual(kept("shortTitle"), "Draft" as NSString)
    }

    // spectra-scenario: web-api-item-writes / Something is in My Publications / refused write to a public item
    func testARefusedWriteDoesNotProposeToWriteIntoAPublicItem() async throws {
        for (published, allowing) in [(true, true), (false, false)] {
            FakeZotero.reset(["KEEP0001": item(["inPublications": published]), "DUPL0001": item(["language": "en"])])
            FakeZotero.fail("PATCH KEEP0001", with: .status(400))
            let refused = try await mergeAgain(allowing: .bool(allowing))
            XCTAssertTrue(refused.text.contains("add only that field to drop_fields"), refused.text)
            XCTAssertEqual(refused.text.contains("write what you want to keep"), !published, refused.text)
        }
    }

    // spectra-scenario: web-api-item-writes / Something is in My Publications / answer that is missing
    func testAMergeStopsWhenItCannotReadWhatIsInMyPublications() async throws {
        for key in ["KEEP0001", "KEEPN001", "KEEPF001", "DUPLN001", "DUPLF002"] {
            for failure in [FakeZotero.Failure.status(500), .noAnswer(done: true), .incompleteList] {
                FakeZotero.reset(family())
                FakeZotero.fail("GET \(key)/children", with: failure)
                var words = ["Error"]
                // A connection that ends says nothing about the request.
                if case .noAnswer = failure {} else { words.append("the child items of \(key)") }
                assertRefused(try await mergeAgain(), saying: words)
            }
        }
        // The server answers 400 for an attachment that can have nothing below it, and for no other item.
        for key in ["DUPLN001", "DUPLF002"] {
            FakeZotero.reset(family())
            FakeZotero.fail("GET \(key)/children", with: .status(400))
            assertRefused(try await mergeAgain(), saying: ["the child items of \(key)"])
        }
        var link = Self.file(below: "DUPL0002", type: "text/html")
        link["linkMode"] = "linked_url"
        FakeZotero.reset(family().merging(["DUPLL002": link]) { $1 })
        assertMerged(try await mergeAgain())
        XCTAssertTrue(FakeZotero.children("KEEP0001").isSuperset(of: ["DUPLL002", "DUPLZ002"]))
    }

    // spectra-scenario: web-api-item-writes / Something is in My Publications / parameter that is not true or false
    func testAllowMyPublicationsWithAnotherValueIsRefused() async throws {
        for value: Value in ["true", 1, ["KEEP0001"]] {
            assertRefused(try await merge([item([:])], into: item(["inPublications": true]), allowing: value), saying: ["allow_my_publications must be true or false"])
        }
    }

    // spectra-scenario: web-api-item-writes / The kept item cannot have a field / tags and collections that are left out
    func testTagsAndCollectionsCanBeLeftOut() async throws {
        let duplicates = [item(["tags": [["tag": "mine"], ["tag": "both"]], "collections": ["AAAA1111", "BBBB2222"], "language": "en"]),
                          item(["tags": [["tag": "mine"], ["tag": "second"]]])]
        let keptItem = item(["tags": [["tag": "both"]], "collections": ["BBBB2222"]])

        let answer = try await merge(duplicates, into: keptItem, dropping: ["tags", "collections"])

        assertMerged(answer)
        XCTAssertEqual(kept("tags"), [["tag": "both"]] as NSArray)
        XCTAssertEqual(kept("collections"), ["BBBB2222"] as NSArray)
        XCTAssertEqual(kept("language"), "en" as NSString)
        for line in ["DUPL0001 tags: mine\n", #"DUPL0001 collections: ["AAAA1111"]"#, "DUPL0002 tags: second\n"] {
            XCTAssertTrue(answer.text.contains("- \(line)"), answer.text)
        }
    }

    // MARK: - Changes during the merge

    // spectra-scenario: web-api-item-writes / The kept item lacks something / kept item loses it again
    func testNothingIsDeletedWhenTheKeptItemLosesWhatItGot() async throws {
        FakeZotero.reset(["KEEP0001": item([:]), "DUPL0001": item(["creators": [Self.ada]])])
        FakeZotero.change("KEEP0001", to: ["creators": [Content]()], after: "PATCH KEEP0001")
        let answer = try await mergeAgain()

        XCTAssertTrue(answer.isError)
        XCTAssertNotNil(FakeZotero.item("DUPL0001"))
        XCTAssertFalse(FakeZotero.writes.contains("DELETE DUPL0001"))
    }

    // spectra-scenario: web-api-item-writes / A duplicate has another value / kept item gets another value during the merge
    func testNothingIsDeletedWhenTheKeptItemGetsAnotherValue() async throws {
        let cases: [(duplicate: Content, kept: Content, change: Content)] = [
            (["language": "en"], [:], ["language": "de"]),
            (["creators": [Self.ada]], [:], ["creators": [Self.team]]),
            (["extra": "PMID: 1"], ["extra": "Citation Key: a"], ["extra": "Citation Key: a\nPMID: 9"]),
            // The merge has nothing to write here
            (["date": "1843"], ["date": "1843"], ["date": "1900"]),
        ]
        for (duplicate, kept, change) in cases {
            FakeZotero.reset(["KEEP0001": item(kept), "DUPL0001": item(duplicate)])
            FakeZotero.change("KEEP0001", to: change, after: duplicate["date"] == nil ? "PATCH KEEP0001" : "GET KEEP0001")
            let answer = try await mergeAgain()

            XCTAssertTrue(answer.isError, answer.text)
            XCTAssertTrue(answer.text.contains("another client changed item KEEP0001"), answer.text)
            XCTAssertNotNil(FakeZotero.item("DUPL0001"), "\(change)")
        }

        // A field that the caller gives up: only the values that the result lists may be lost.
        FakeZotero.reset(["KEEP0001": item(["language": "en"]), "DUPL0001": item(["language": "en"])])
        FakeZotero.change("KEEP0001", to: ["language": "de"], after: "GET KEEP0001")
        let answer = try await mergeAgain(dropping: ["language"])
        XCTAssertTrue(answer.isError, answer.text)
        XCTAssertNotNil(FakeZotero.item("DUPL0001"))
    }

    // spectra-scenario: web-api-item-writes / A duplicate has another value / kept item gets another type during the merge
    func testNothingIsDeletedWhenTheKeptItemCanNoLongerHaveAField() async throws {
        FakeZotero.reset(["KEEP0001": item(["ISSN": "1234-5678"]), "DUPL0001": item(["ISSN": "1234-5678"])])
        FakeZotero.change("KEEP0001", to: ["itemType": "conferencePaper"], after: "GET KEEP0001")
        let answer = try await mergeAgain()

        XCTAssertTrue(answer.isError, answer.text)
        XCTAssertNil(kept("ISSN"))
        XCTAssertNotNil(FakeZotero.item("DUPL0001"))
    }

    // spectra-scenario: web-api-item-writes / The kept item lacks something / text with spaces around it
    func testSpacesThatTheServerLeavesOutAreNotAnotherValue() async throws {
        assertMerged(try await merge([item(["language": " en ", "date": "1843 "])], into: item(["date": "1843"])))
        XCTAssertEqual(kept("language"), "en" as NSString)
    }

    // spectra-scenario: web-api-item-writes / An item that a merge cannot carry over / unreadable relations
    func testRelationsThatCannotBeReadStopTheMerge() async throws {
        for relations: Any in ["text", ["dc:relation": 7]] {
            assertRefused(try await merge([item(["relations": relations])], into: item([:])), saying: ["DUPL0001"])
            assertRefused(try await merge([item(["relations": ["dc:relation": "http://zotero.org/users/1/items/OTHER001"]])], into: item(["relations": relations])),
                          saying: ["KEEP0001"])
            // There is nothing to compare them with, and they stay as they are.
            assertMerged(try await merge([item([:])], into: item(["relations": relations])))
        }
    }
}
