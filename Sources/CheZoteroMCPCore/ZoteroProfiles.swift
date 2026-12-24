// Sources/CheZoteroMCPCore/ZoteroProfiles.swift
//
// Finds the databases that the Zotero app on this computer uses. The app keeps the folder of its data in the settings of
// each profile and writes it there at every start, for the standard folder ~/Zotero too
// (https://github.com/zotero/zotero, chrome/content/zotero/xpcom/dataDirectory.js).

import Foundation

struct ZoteroProfiles {
    /// The folder that has `profiles.ini`.
    let folder: URL

    static let standard = ZoteroProfiles(
        folder: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Zotero"))

    /// The database of every profile, each one once. Throws when it is not certain which database a profile uses.
    func databasePaths() throws -> [String] {
        var paths: [String] = []
        for profile in try profileFolders() {
            guard let files = try? FileManager.default.contentsOfDirectory(atPath: profile.path) else {
                throw Unknown("the folder of the Zotero profile \(profile.path) cannot be read. \(Self.howToRemoveAProfile)")
            }
            // A profile that was never started has a folder without settings, and no data yet.
            guard files.contains("prefs.js") else { continue }
            let path = try dataFolder(of: profile).appendingPathComponent("zotero.sqlite").standardizedFileURL.path
            guard FileManager.default.fileExists(atPath: path) else {
                throw Unknown("the Zotero profile \(profile.path) uses \(path), which was not found. \(Self.howToRemoveAProfile)")
            }
            if !paths.contains(path) { paths.append(path) }
        }
        guard !paths.isEmpty else { throw Unknown("no Zotero profile with settings was found at \(folder.path). Start Zotero once on this computer") }
        return paths
    }

    /// The folders of the profiles that `profiles.ini` lists.
    private func profileFolders() throws -> [URL] {
        var profiles: [[String: String]] = []
        var isProfile = false
        for line in try lines(of: folder.appendingPathComponent("profiles.ini")) {
            if line.hasPrefix("[") {
                isProfile = line.hasPrefix("[Profile")
                if isProfile { profiles.append([:]) }
            } else if isProfile, let equals = line.firstIndex(of: "=") {
                profiles[profiles.count - 1][String(line[..<equals])] = String(line[line.index(after: equals)...])
            }
        }
        return try profiles.map { profile in
            guard let path = profile["Path"], !path.isEmpty else { throw Unknown("a profile in \(folder.path)/profiles.ini has no path. \(Self.howToRemoveAProfile)") }
            return profile["IsRelative"] == "1" ? folder.appendingPathComponent(path) : URL(fileURLWithPath: path)
        }
    }

    private func dataFolder(of profile: URL) throws -> URL {
        guard let settings = try? lines(of: profile.appendingPathComponent("prefs.js")) else {
            throw Unknown("the settings of the Zotero profile \(profile.path) cannot be read. \(Self.howToRemoveAProfile)")
        }
        guard Self.value(of: "extensions.zotero.useDataDir", in: settings) as? Bool == true,
              let path = Self.value(of: "extensions.zotero.dataDir", in: settings) as? String, path.hasPrefix("/") else {
            throw Unknown("the settings of the Zotero profile \(profile.path) do not say which data folder it uses. Start Zotero once with this profile and quit it. \(Self.howToRemoveAProfile)")
        }
        return URL(fileURLWithPath: path)
    }

    /// The value in the last line `user_pref("name", value);` for the name. Zotero writes the values as JSON has them.
    private static func value(of name: String, in settings: [String]) -> Any? {
        let start = "user_pref(\"\(name)\", ", end = ");"
        guard let line = settings.last(where: { $0.hasPrefix(start) && $0.hasSuffix(end) }) else { return nil }
        let value = Data(line.dropFirst(start.count).dropLast(end.count).utf8)
        return try? JSONSerialization.jsonObject(with: value, options: .fragmentsAllowed)
    }

    private func lines(of file: URL) throws -> [String] {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { throw Unknown("\(file.path) cannot be read. Start Zotero once on this computer") }
        return text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static let howToRemoveAProfile = "If this profile is no longer used, remove it in the profile manager of Zotero"

    /// It is not certain which database Zotero uses. The text says what to do about it.
    struct Unknown: LocalizedError {
        let errorDescription: String?
        init(_ reason: String) { errorDescription = reason }
    }
}
