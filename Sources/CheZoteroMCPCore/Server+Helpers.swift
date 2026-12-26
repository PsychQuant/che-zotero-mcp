// Server+Helpers.swift — Formatting and value extraction helpers
import Foundation
import CheMCPKit

extension CheZoteroMCPServer {

    func formatItems(_ items: [ZoteroItem], header: String) -> String {
        if items.isEmpty { return "\(header): no results." }

        var lines = ["\(header) (\(items.count)):"]
        for (i, item) in items.enumerated() {
            let creators = item.creators.isEmpty ? "" : " — \(item.creators.joined(separator: ", "))"
            let date = item.date ?? "n.d."
            lines.append("\(i + 1). [\(item.itemType)] \(item.title)\(creators) (\(date)) [key: \(item.key)]")
        }
        return lines.joined(separator: "\n")
    }

    func formatItemDetail(_ item: ZoteroItem) -> String {
        var lines: [String] = []
        lines.append("Title: \(item.title)")
        lines.append("Type: \(item.itemType)")
        lines.append("Key: \(item.key)")

        // Detailed creators with roles
        if !item.creatorDetails.isEmpty {
            for c in item.creatorDetails {
                let name = c.firstName.isEmpty ? c.lastName : "\(c.firstName) \(c.lastName)"
                lines.append("Creator [\(c.creatorType)]: \(name)")
            }
        }

        // All fields (skip title, abstractNote — shown separately)
        let skipFields: Set<String> = ["title", "abstractNote"]
        let fieldOrder = ["date", "publicationTitle", "bookTitle", "volume", "issue", "pages",
                          "publisher", "place", "edition", "series", "DOI", "url", "ISBN", "ISSN",
                          "journalAbbreviation", "language", "thesisType", "university",
                          "institution", "reportNumber", "reportType", "websiteTitle",
                          "meetingName", "presentationType", "conferenceName",
                          "numberOfVolumes", "numPages", "shortTitle", "originalDate",
                          "accessDate", "rights", "extra", "citationKey", "libraryCatalog",
                          "archive", "archiveLocation", "callNumber"]

        // Output fields in order, then any remaining
        var outputted: Set<String> = skipFields
        for fieldName in fieldOrder {
            if let value = item.allFields[fieldName], !value.isEmpty {
                lines.append("\(fieldName): \(value)")
                outputted.insert(fieldName)
            }
        }
        for (fieldName, value) in item.allFields.sorted(by: { $0.key < $1.key }) {
            if !outputted.contains(fieldName) && !value.isEmpty {
                lines.append("\(fieldName): \(value)")
            }
        }

        if !item.tags.isEmpty { lines.append("Tags: \(item.tags.joined(separator: ", "))") }
        if !item.collections.isEmpty { lines.append("Collections: \(item.collections.joined(separator: ", "))") }
        lines.append("Date Added: \(item.dateAdded)")
        if let abstract = item.abstractNote, !abstract.isEmpty {
            lines.append("\nAbstract:\n\(abstract)")
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - What an import finds in the local database

/// Which references of an import the personal library on this computer has, by DOI or by title.
struct LocalDuplicates {
    var dois = Set<String>()
    var titles = Set<String>()
    /// What the result of the import has to say when the database did not answer.
    var warning: String?

    func contains(doi: String) -> Bool { dois.contains(DOIIndex.normalized(doi)) }
    func contains(title: String?) -> Bool { titles.contains(DOIIndex.normalizedTitle(title ?? "")) }

    /// The references that the import leaves out, for its result: those with a DOI, and those without one.
    func leftOut(withDOI: [(title: String, doi: String)], titles: [String?]) -> [String] {
        let lines = withDOI.filter { contains(doi: $0.doi) }.map { "  ✓ \($0.title) [doi:\($0.doi)]" }
            + titles.filter { contains(title: $0) }.map { "  ✓ \($0 ?? "") (an item has the same title)" }
        return lines.isEmpty ? [] : ["--- Already in Zotero (skipping) ---"] + lines + [""]
    }
}

extension CheZoteroMCPServer {
    func alreadyInZotero(dois: [String], titles: [String] = []) -> LocalDuplicates {
        guard !(dois + titles).isEmpty else { return LocalDuplicates() }
        do {
            let local = try reader.doisAndTitles()
            return LocalDuplicates(
                dois: local.dois.intersection(dois.map(DOIIndex.normalized)),
                titles: local.titles.intersection(titles.map(DOIIndex.normalizedTitle))
            )
        } catch {
            return LocalDuplicates(warning: "⚠️ \(dois.count + titles.count) references could not be checked in the Zotero database on this computer, so they are "
                + "not listed as already in Zotero (\(error.localizedDescription)). An import looks for every DOI on the server before it adds an item, "
                + "but it cannot find duplicates of references without a DOI.")
        }
    }
}

/// Adds the DOIs of an import one after the other. After a check for duplicates has failed, it does not ask the server again for the
/// other DOIs: each of these checks could be another attempt to read the whole library.
struct DOIImport {
    let api: ZoteroWebAPI
    let resolver: DOIResolver
    let collectionKeys: [String]
    let tags: [String]
    private var failure: String?

    init(api: ZoteroWebAPI, resolver: DOIResolver, collectionKeys: [String], tags: [String]) {
        (self.api, self.resolver, self.collectionKeys, self.tags) = (api, resolver, collectionKeys, tags)
    }

    mutating func add(_ doi: String) async throws -> (key: String, summary: String, isDuplicate: Bool) {
        if let failure { throw DuplicateCheckFailed(what: "an item with DOI \(doi)", reason: "not tried, because the check before failed: \(failure)") }
        do {
            return try await api.addItemByDOI(doi: doi, collectionKeys: collectionKeys, tags: tags, resolver: resolver)
        } catch let error as DuplicateCheckFailed {
            failure = error.reason
            throw error
        }
    }
}

// MARK: - Module-level Value Helpers

/// Extract Int from a Value that is a whole number, or text that holds one: models send both.
func intFromValue(_ value: Value?) -> Int? {
    guard let value = value else { return nil }
    return value.intValue ?? value.doubleValue.flatMap { Int(exactly: $0) } ?? value.stringValue.flatMap(Int.init)
}

/// Extract an array of strings from a Value (handles JSON array of strings).
func extractStringArray(_ value: Value?) -> [String] {
    guard let value = value, case .array(let arr) = value else { return [] }
    return arr.compactMap(\.stringValue)
}
