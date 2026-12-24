// Server+WriteHandlers.swift — Zotero Web API write operation handlers
import Foundation
import MCP

extension CheZoteroMCPServer {

    func requireWebAPI() -> CallTool.Result? {
        if webAPI == nil {
            return CallTool.Result(
                content: [.text("Write operations require ZOTERO_API_KEY environment variable. Get your key at https://www.zotero.org/settings/keys/new — then restart with: ZOTERO_API_KEY=your_key")],
                isError: true
            )
        }
        return nil
    }

    func handleCreateCollection(_ params: CallTool.Parameters) async throws -> CallTool.Result {
        if let err = requireWebAPI() { return err }
        let api = webAPI!
        let target = resolveLibraryTarget(from: params)

        let name = params.arguments?["name"]?.stringValue ?? ""
        let parentKey = params.arguments?["parent_key"]?.stringValue

        let result = try await api.createCollection(name: name, parentKey: parentKey, target: target)

        if result.isDuplicate {
            return CallTool.Result(
                content: [.text("Skipped (duplicate): collection \"\(name)\" already exists [key: \(result.key)]")],
                isError: false
            )
        }

        var text = "Collection created: \"\(name)\" [key: \(result.key)]"
        if let pk = parentKey {
            text += " (sub-collection of \(pk))"
        }
        text += "\nNote: Zotero desktop will sync on next cycle to reflect this change locally."
        return CallTool.Result(content: [.text(text)], isError: false)
    }

    func handleAddItemByDOI(_ params: CallTool.Parameters) async throws -> CallTool.Result {
        if let err = requireWebAPI() { return err }
        let api = webAPI!
        let target = resolveLibraryTarget(from: params)

        let doi = params.arguments?["doi"]?.stringValue ?? ""
        let collectionKeys = extractStringArray(params.arguments?["collection_keys"])
        let tags = extractStringArray(params.arguments?["tags"])

        let result = try await api.addItemByDOI(
            doi: doi,
            collectionKeys: collectionKeys,
            tags: tags,
            resolver: doiResolver,
            target: target
        )

        if result.isDuplicate {
            return CallTool.Result(
                content: [.text("Skipped (duplicate): \(result.summary)")],
                isError: false
            )
        }

        var text = "Item added to Zotero: \(result.summary)"
        if !collectionKeys.isEmpty {
            text += "\nAdded to collections: \(collectionKeys.joined(separator: ", "))"
        }
        if !tags.isEmpty {
            text += "\nTags: \(tags.joined(separator: ", "))"
        }
        text += "\nNote: Zotero desktop will sync on next cycle to reflect this change locally."
        return CallTool.Result(content: [.text(text)], isError: false)
    }

    func handleCreateItem(_ params: CallTool.Parameters) async throws -> CallTool.Result {
        if let err = requireWebAPI() { return err }
        let api = webAPI!
        let target = resolveLibraryTarget(from: params)

        let itemType = params.arguments?["item_type"]?.stringValue ?? "journalArticle"
        let title = params.arguments?["title"]?.stringValue ?? ""
        let doi = params.arguments?["doi"]?.stringValue
        let publicationTitle = params.arguments?["publication_title"]?.stringValue
        let date = params.arguments?["date"]?.stringValue
        let abstract = params.arguments?["abstract"]?.stringValue
        let collectionKeys = extractStringArray(params.arguments?["collection_keys"])
        let tags = extractStringArray(params.arguments?["tags"])

        // Idempotency check: if DOI is provided, check if it already exists
        if let doi = doi, !doi.isEmpty {
            if let existing = try? await api.searchItemByDOI(doi: doi, target: target) {
                return CallTool.Result(
                    content: [.text("Skipped (duplicate): item with DOI \(doi) already exists [key: \(existing.key)]")],
                    isError: false
                )
            }
        }

        // Parse creators from JSON array
        var creators: [ZoteroAPICreator] = []
        if let creatorsValue = params.arguments?["creators"],
           case .array(let creatorsArray) = creatorsValue {
            for creatorValue in creatorsArray {
                if case .object(let dict) = creatorValue {
                    let firstName = dict["firstName"]?.stringValue
                    let lastName = dict["lastName"]?.stringValue
                    if firstName != nil || lastName != nil {
                        creators.append(ZoteroAPICreator(firstName: firstName, lastName: lastName))
                    }
                }
            }
        }

        var itemData: [String: Any] = [
            "itemType": itemType,
            "title": title,
        ]

        if !creators.isEmpty {
            itemData["creators"] = creators.map { c -> [String: Any] in
                var d: [String: Any] = ["creatorType": c.creatorType]
                if let fn = c.firstName { d["firstName"] = fn }
                if let ln = c.lastName { d["lastName"] = ln }
                return d
            }
        }
        if let v = doi { itemData["DOI"] = v }
        if let v = publicationTitle {
            // Map publication_title to the correct Zotero field based on item type
            switch itemType {
            case "conferencePaper":
                itemData["conferenceName"] = v
            case "presentation":
                itemData["meetingName"] = v
            case "bookSection":
                itemData["bookTitle"] = v
            case "encyclopediaArticle":
                itemData["encyclopediaTitle"] = v
            case "dictionaryEntry":
                itemData["dictionaryTitle"] = v
            default:
                // journalArticle, newspaperArticle, magazineArticle, etc.
                itemData["publicationTitle"] = v
            }
        }
        if let v = date { itemData["date"] = v }
        if let v = abstract { itemData["abstractNote"] = v }
        if !tags.isEmpty { itemData["tags"] = tags.map { ["tag": $0] } }
        if !collectionKeys.isEmpty { itemData["collections"] = collectionKeys }

        let result = try await api.createItem(itemData, target: target)

        var text = "Item created: \"\(title)\" [\(itemType)] [key: \(result.key)]"
        if !collectionKeys.isEmpty {
            text += "\nIn collections: \(collectionKeys.joined(separator: ", "))"
        }
        text += "\nNote: Zotero desktop will sync on next cycle to reflect this change locally."
        return CallTool.Result(content: [.text(text)], isError: false)
    }

    func handleAddToCollection(_ params: CallTool.Parameters) async throws -> CallTool.Result {
        if let err = requireWebAPI() { return err }
        let api = webAPI!
        let target = resolveLibraryTarget(from: params)

        let itemKey = params.arguments?["item_key"]?.stringValue ?? ""
        let collectionKey = params.arguments?["collection_key"]?.stringValue ?? ""

        // The list replaces the one on the server, so it comes from the server, with the version it belongs to.
        let item = try await api.getItem(itemKey: itemKey, target: target)
        let collections = try item.collections()
        if collections.contains(collectionKey) {
            return CallTool.Result(
                content: [.text("Item \(itemKey) is already in collection \(collectionKey). Nothing was changed.")],
                isError: false
            )
        }

        try await api.patchItem(itemKey: itemKey, fields: ["collections": collections + [collectionKey]], version: item.version, target: target)

        return CallTool.Result(
            content: [.text("Item \(itemKey) added to collection \(collectionKey).\nNote: Zotero desktop will sync on next cycle.")],
            isError: false
        )
    }

    func handleDeleteCollection(_ params: CallTool.Parameters) async throws -> CallTool.Result {
        if let err = requireWebAPI() { return err }
        let api = webAPI!
        let target = resolveLibraryTarget(from: params)

        let collectionKey = params.arguments?["collection_key"]?.stringValue ?? ""

        let version = try await api.getCollectionVersion(collectionKey: collectionKey, target: target)
        try await api.deleteCollection(collectionKey: collectionKey, version: version, target: target)

        return CallTool.Result(
            content: [.text("Collection deleted: \(collectionKey)\nItems inside were NOT deleted — only the collection container was removed.\nNote: Zotero desktop will sync on next cycle.")],
            isError: false
        )
    }

    func handleNormalizeTitles(_ params: CallTool.Parameters) async throws -> CallTool.Result {
        if let err = requireWebAPI() { return err }
        let api = webAPI!
        let target = resolveLibraryTarget(from: params)

        let dryRun = params.arguments?["dry_run"]?.boolValue ?? true

        // Resolve items
        var items: [ZoteroItem] = []
        if let keysValue = params.arguments?["item_keys"],
           case .array(let keysArray) = keysValue {
            let keys = keysArray.compactMap(\.stringValue)
            items = try keys.compactMap { try reader.getItem(key: $0) }
        } else if let collKey = params.arguments?["collection_key"]?.stringValue, !collKey.isEmpty {
            items = try reader.getItemsInCollection(collectionKey: collKey, limit: 500)
        }

        if items.isEmpty {
            return CallTool.Result(
                content: [.text("No items found. Provide item_keys or collection_key.")],
                isError: true
            )
        }

        let results = TitleNormalizer.normalizeBatch(items)
        let changed = results.filter { $0.changed }

        if changed.isEmpty {
            return CallTool.Result(
                content: [.text("All \(items.count) titles are already in sentence case. No changes needed.")],
                isError: false
            )
        }

        var output: [String] = []
        output.append("## Title Normalization \(dryRun ? "(DRY RUN)" : "(APPLIED)")")
        output.append("Items scanned: \(items.count)")
        output.append("Titles to change: \(changed.count)")
        output.append("Already sentence case: \(items.count - changed.count)")
        output.append("")

        var writeErrors: [String] = []

        for result in changed {
            output.append("### [\(result.itemKey)]")
            output.append("  Before: \(result.originalTitle)")
            output.append("  After:  \(result.normalizedTitle)")
            if !result.protectedWords.isEmpty {
                output.append("  Protected: \(result.protectedWords.joined(separator: ", "))")
            }

            if !dryRun {
                do {
                    // The new title was computed from the local one, which may be older than the server's.
                    let item = try await api.getItem(itemKey: result.itemKey, target: target)
                    guard item.title == result.originalTitle else {
                        throw ZoteroWebAPIError.writeFailed("the title on the server is different (\(item.title ?? "none")), so it was kept. Sync Zotero, then try again.")
                    }
                    try await api.patchItem(itemKey: result.itemKey, fields: ["title": result.normalizedTitle], version: item.version, target: target)
                    output.append("  Status: ✓ Updated")
                } catch {
                    output.append("  Status: ✗ Error: \(error.localizedDescription)")
                    writeErrors.append(result.itemKey)
                }
            }
            output.append("")
        }

        if !dryRun {
            output.append("---")
            output.append("Updated: \(changed.count - writeErrors.count) / \(changed.count)")
            if !writeErrors.isEmpty {
                output.append("Failed: \(writeErrors.joined(separator: ", "))")
            }
            output.append("Note: Zotero desktop will sync on next cycle to reflect changes locally.")
        } else {
            output.append("---")
            output.append("This is a preview. Set dry_run=false to apply changes via Zotero Web API.")
        }

        return CallTool.Result(content: [.text(output.joined(separator: "\n"))], isError: false)
    }

    func handleFindDuplicates(_ params: CallTool.Parameters) async throws -> CallTool.Result {
        if let err = requireWebAPI() { return err }
        let api = webAPI!
        let target = resolveLibraryTarget(from: params)

        let action = params.arguments?["action"]?.stringValue ?? "scan"

        switch action {
        case "scan":
            return try handleDuplicateScan(params)
        case "merge":
            return try await handleDuplicateMerge(params, api: api, target: target)
        default:
            return CallTool.Result(
                content: [.text("Unknown action: \(action). Use 'scan' or 'merge'.")],
                isError: true
            )
        }
    }

    private func handleDuplicateScan(_ params: CallTool.Parameters) throws -> CallTool.Result {
        // Resolve items to scan
        var items: [ZoteroItem] = []
        if let keysValue = params.arguments?["item_keys"],
           case .array(let keysArray) = keysValue {
            let keys = keysArray.compactMap(\.stringValue)
            items = try keys.compactMap { try reader.getItem(key: $0) }
        } else if let collKey = params.arguments?["collection_key"]?.stringValue, !collKey.isEmpty {
            items = try reader.getItemsInCollection(collectionKey: collKey, limit: 500)
        } else {
            items = try reader.getAllItems()
        }

        if items.isEmpty {
            return CallTool.Result(
                content: [.text("No items found to scan.")],
                isError: true
            )
        }

        let groups = DuplicateDetector.scan(items: items)

        if groups.isEmpty {
            return CallTool.Result(
                content: [.text("No duplicates found among \(items.count) items.")],
                isError: false
            )
        }

        var output: [String] = []
        output.append("## Duplicate Scan Results")
        output.append("Items scanned: \(items.count)")
        output.append("Duplicate groups found: \(groups.count)")
        output.append("")

        for (idx, group) in groups.enumerated() {
            output.append("### Group \(idx + 1) [\(group.confidence.rawValue) confidence]")
            output.append("Reason: \(group.reason)")
            output.append("Recommended keep: \(group.recommendedKeep)")
            output.append("")

            for item in group.items {
                let isKeep = item.key == group.recommendedKeep
                let marker = isKeep ? " <-- KEEP" : ""
                let creators = item.creators.prefix(3).joined(separator: ", ")
                let etAl = item.creators.count > 3 ? " et al." : ""
                let date = item.date ?? "n.d."
                let doi = item.DOI ?? ""
                output.append("  - [\(item.key)] [\(item.itemType)] \(item.title)")
                output.append("    \(creators)\(etAl) (\(date))\(doi.isEmpty ? "" : " DOI: \(doi)")\(marker)")
            }
            output.append("")
        }

        output.append("---")
        output.append("To merge a group, call with action='merge', keep_key='<key>', delete_keys=['<key1>', '<key2>']")
        output.append("Merge will: (1) union tags and collections into keep item, (2) fill missing fields from deleted items, (3) delete the duplicate items.")

        return CallTool.Result(content: [.text(output.joined(separator: "\n"))], isError: false)
    }

    private func handleDuplicateMerge(_ params: CallTool.Parameters, api: ZoteroWebAPI, target: LibraryTarget = .user) async throws -> CallTool.Result {
        guard let keepKey = params.arguments?["keep_key"]?.stringValue, !keepKey.isEmpty else {
            return CallTool.Result(
                content: [.text("merge requires keep_key parameter.")],
                isError: true
            )
        }

        let deleteKeys = extractStringArray(params.arguments?["delete_keys"])
        if deleteKeys.isEmpty {
            return CallTool.Result(
                content: [.text("merge requires delete_keys parameter (array of item keys to merge and delete).")],
                isError: true
            )
        }

        if deleteKeys.contains(keepKey) {
            return CallTool.Result(
                content: [.text("keep_key \(keepKey) is also in delete_keys, so the item to keep would be deleted. Nothing was changed.")],
                isError: true
            )
        }

        // Read every item from the server before the first write: the local database may not have the latest tags,
        // collections and fields, and what is missing here would be overwritten or deleted.
        let primary = try await mergeableItem(keepKey, api: api, target: target)
        var secondaries: [ZoteroServerItem] = []
        for key in deleteKeys {
            secondaries.append(try await mergeableItem(key, api: api, target: target))
        }

        let merge = try DuplicateDetector.computeMerge(primary: primary, secondaries: secondaries)

        var output: [String] = []
        output.append("## Merge Result")
        output.append("Keeping: [\(keepKey)] \(primary.title ?? "(untitled)")")
        output.append("")

        // One write for all changes to the kept item, with the version it was read at
        var changes: [String: Any] = merge.fieldsToFill
        if !merge.addedTags.isEmpty {
            changes["tags"] = try primary.tags() + merge.addedTags
            output.append("Tags merged: +\(merge.addedTags.compactMap { $0["tag"] as? String }.sorted().joined(separator: ", "))")
        }
        if !merge.addedCollections.isEmpty {
            changes["collections"] = try primary.collections() + merge.addedCollections
            output.append("Collections merged: +\(merge.addedCollections.count) collection(s)")
        }
        if !merge.fieldsToFill.isEmpty {
            output.append("Fields filled from duplicates: \(merge.fieldsToFill.keys.sorted().joined(separator: ", "))")
        }
        if !changes.isEmpty {
            try await api.patchItem(itemKey: keepKey, fields: changes, version: primary.version, target: target)
        }

        // Delete each duplicate only if it is still as it was when it was read
        var deletedKeys: [String] = []
        var deleteErrors: [String] = []
        for item in secondaries {
            do {
                try await api.deleteItem(itemKey: item.key, version: item.version, target: target)
                deletedKeys.append(item.key)
            } catch {
                deleteErrors.append("\(item.key): \(error.localizedDescription)")
            }
        }

        output.append("")
        output.append("Deleted \(deletedKeys.count)/\(deleteKeys.count) duplicate(s): \(deletedKeys.joined(separator: ", "))")
        if !deleteErrors.isEmpty {
            output.append("Delete errors:")
            for err in deleteErrors {
                output.append("  - \(err)")
            }
        }
        output.append("")
        output.append("Note: Zotero desktop will sync on next cycle to reflect changes locally.")

        return CallTool.Result(content: [.text(output.joined(separator: "\n"))], isError: false)
    }

    /// Reads an item for a merge. A merge carries over tags, collections and fields only, so an attachment, note or
    /// annotation is refused: its file or text would be lost.
    private func mergeableItem(_ key: String, api: ZoteroWebAPI, target: LibraryTarget) async throws -> ZoteroServerItem {
        let item = try await api.getItem(itemKey: key, target: target)
        if ["attachment", "note", "annotation"].contains(item.itemType) {
            throw ZoteroWebAPIError.writeFailed("item \(key) is of type \(item.itemType), which cannot be merged. Nothing was changed.")
        }
        return item
    }

    func handleAddAttachment(_ params: CallTool.Parameters) async throws -> CallTool.Result {
        if let err = requireWebAPI() { return err }
        let api = webAPI!
        let target = resolveLibraryTarget(from: params)

        let itemKey = params.arguments?["item_key"]?.stringValue ?? ""
        let filePath = params.arguments?["file_path"]?.stringValue ?? ""
        let title = params.arguments?["title"]?.stringValue

        // Validate file exists
        guard FileManager.default.fileExists(atPath: filePath) else {
            return CallTool.Result(
                content: [.text("File not found: \(filePath)")],
                isError: true
            )
        }

        // Validate file size (Zotero limit: 300 MB for personal storage)
        let attrs = try FileManager.default.attributesOfItem(atPath: filePath)
        let fileSize = attrs[.size] as? Int ?? 0
        let fileSizeMB = Double(fileSize) / (1024 * 1024)

        let result = try await api.addAttachment(
            parentItemKey: itemKey,
            filePath: filePath,
            title: title,
            target: target
        )

        let sizeStr = fileSizeMB < 1
            ? "\(fileSize) bytes"
            : String(format: "%.1f MB", fileSizeMB)

        var text = "Attachment uploaded: \(result.filename) (\(sizeStr))"
        text += "\nAttachment key: \(result.attachmentKey)"
        text += "\nParent item: \(itemKey)"
        text += "\nNote: Zotero desktop will sync on next cycle to reflect this change locally."
        return CallTool.Result(content: [.text(text)], isError: false)
    }

    func handleSetInPublications(_ params: CallTool.Parameters) async throws -> CallTool.Result {
        if let err = requireWebAPI() { return err }
        let api = webAPI!

        let itemKey = params.arguments?["item_key"]?.stringValue ?? ""
        let inPublications = params.arguments?["in_publications"]?.boolValue ?? true

        let version = try await api.getItemVersion(itemKey: itemKey)
        try await api.setInPublications(itemKey: itemKey, inPublications: inPublications, version: version)

        let action = inPublications ? "added to" : "removed from"
        return CallTool.Result(
            content: [.text("Item \(itemKey) \(action) My Publications.\nNote: Zotero desktop will sync on next cycle.")],
            isError: false
        )
    }

    func handleDeleteItem(_ params: CallTool.Parameters) async throws -> CallTool.Result {
        if let err = requireWebAPI() { return err }
        let api = webAPI!
        let target = resolveLibraryTarget(from: params)

        let itemKey = params.arguments?["item_key"]?.stringValue ?? ""

        // Get current version (required for delete)
        let version = try await api.getItemVersion(itemKey: itemKey, target: target)
        try await api.deleteItem(itemKey: itemKey, version: version, target: target)

        return CallTool.Result(
            content: [.text("Item deleted: \(itemKey)\nNote: Zotero desktop will sync on next cycle to reflect this change locally.")],
            isError: false
        )
    }
}
