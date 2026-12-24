import XCTest

/// `CheZoteroMCP --version` (issue #3). The program runs with a home folder of its own, so a program that starts the
/// server instead cannot open the real Zotero library.
final class VersionFlagTests: XCTestCase {

    // spectra-scenario: command-line / Version asked by a hook / standard input stays open
    func testVersionIsPrintedWithoutStartingTheServer() throws {
        let program = Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appendingPathComponent("CheZoteroMCP")
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("che-zotero-mcp-home-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }

        let process = Process(), input = Pipe(), output = Pipe(), errors = Pipe()
        process.executableURL = program
        process.arguments = ["--version"]
        process.environment = ["CFFIXED_USER_HOME": home.path, "HOME": home.path]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        let ended = expectation(description: "the program ends although standard input stays open")
        process.terminationHandler = { _ in ended.fulfill() }
        try process.run()
        guard XCTWaiter().wait(for: [ended], timeout: 30) == .completed else {
            process.terminate()
            return XCTFail("the program is still running")
        }

        let printed = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        XCTAssertEqual(process.terminationStatus, 0)
        XCTAssertNotNil(printed.range(of: #"^\d+\.\d+\.\d+\n$"#, options: .regularExpression), "printed: \(printed)")
        XCTAssertEqual(String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self), "")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: home.path), [])
    }

    // spectra-scenario: command-line / A release changes the number / no second number in the source
    func testTheSourceContainsTheVersionOnce() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }

        let withNumber = try files.filter {
            try String(contentsOf: $0, encoding: .utf8).range(of: #""[^"\n]*\d+\.\d+\.\d+[^"\n]*""#, options: .regularExpression) != nil
        }

        XCTAssertEqual(withNumber.map(\.lastPathComponent), ["Version.swift"])
    }
}
