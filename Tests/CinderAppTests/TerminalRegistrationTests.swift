import XCTest
@testable import CinderApp

final class TerminalRegistrationTests: XCTestCase {
    private let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: home.path) { try FileManager.default.removeItem(at: home) }
    }

    func testCopyingThePromptCommandRequiresNoRegistrationOrSearchPath() throws {
        let executable = home.appendingPathComponent("Kim's $(echo hi) (Beta).app/Contents/MacOS/Cinder")
        let files = FileManager.default
        try files.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.createSymbolicLink(at: executable, withDestinationURL: URL(fileURLWithPath: "/bin/echo"))
        let registration = TerminalRegistration(home: home, executable: executable)
        let command = try XCTUnwrap(registration.promptCommand)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-f", "-c", command]
        process.environment = ["PATH": "/usr/bin:/bin"]
        let output = Pipe()
        process.standardOutput = output
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        XCTAssertEqual(output.fileHandleForReading.readDataToEndOfFile(), Data("cli\n".utf8))
        XCTAssertEqual(registration.status, .available)
        XCTAssertNil(TerminalRegistration(home: home, executable: nil).promptCommand)
        let multiline = home.appendingPathComponent("two\nlines")
        try files.createSymbolicLink(at: multiline, withDestinationURL: executable)
        XCTAssertNil(TerminalRegistration(home: home, executable: multiline).promptCommand)
    }

    func testRegisterExecuteAndRemoveOnlyOwnLauncher() throws {
        let executable = home.appendingPathComponent("Kim's $(echo hi) (Dev).app/Contents/MacOS/Cinder")
        let registration = TerminalRegistration(home: home, executable: executable)
        XCTAssertEqual(registration.status, .unavailable)
        let files = FileManager.default
        try files.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "#!/bin/sh\nprintf '%s\\n' \"$@\"\n".write(to: executable, atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        XCTAssertEqual(registration.status, .available)
        try registration.register()
        XCTAssertEqual(registration.status, .registered)
        XCTAssertThrowsError(try registration.register())
        let process = Process()
        process.executableURL = registration.command
        process.arguments = ["start", "--device", "USB DAC $HOME"]
        let output = Pipe()
        process.standardOutput = output
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "start\n--device\nUSB DAC $HOME\n")
        try registration.unregister()
        XCTAssertEqual(registration.status, .available)
        XCTAssertTrue(files.fileExists(atPath: executable.path))
        XCTAssertFalse(files.fileExists(atPath: home.appendingPathComponent(".zshrc").path))
    }

    func testLauncherWithoutExecutePermissionCanBeRemovedAndRegisteredAgain() throws {
        let registration = TerminalRegistration(home: home, executable: URL(fileURLWithPath: "/bin/echo"))
        try registration.register()
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: registration.command.path)
        XCTAssertEqual(registration.status, .notExecutable)
        XCTAssertThrowsError(try registration.register())
        try registration.unregister()
        try registration.register()
        XCTAssertEqual(registration.status, .registered)
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: registration.command.path))
    }

    func testEmptyCommandDirectoryAndBlockedParentHaveDifferentStatuses() throws {
        let registration = TerminalRegistration(home: home, executable: URL(fileURLWithPath: "/bin/echo"))
        let bin = registration.command.deletingLastPathComponent()
        let files = FileManager.default
        try files.createDirectory(at: bin, withIntermediateDirectories: true)
        XCTAssertEqual(registration.status, .available)
        try files.removeItem(at: bin)
        let contents = Data("existing file".utf8)
        try contents.write(to: bin)
        XCTAssertEqual(registration.status, .unavailable)
        XCTAssertThrowsError(try registration.register())
        XCTAssertEqual(try Data(contentsOf: bin), contents)
    }

    func testLeaveConflictingFilesAndDanglingLinksUntouched() throws {
        let registration = TerminalRegistration(home: home, executable: URL(fileURLWithPath: "/bin/echo"))
        let files = FileManager.default
        try registration.register()
        let local = Data("user command".utf8)
        try local.write(to: registration.command)
        XCTAssertEqual(registration.status, .occupied)
        XCTAssertThrowsError(try registration.unregister())
        XCTAssertThrowsError(try registration.register())
        XCTAssertEqual(try Data(contentsOf: registration.command), local)
        try files.removeItem(at: registration.command)
        try files.createSymbolicLink(atPath: registration.command.path, withDestinationPath: "missing")
        XCTAssertEqual(registration.status, .occupied)
        XCTAssertThrowsError(try registration.register())
        XCTAssertThrowsError(try registration.unregister())
        XCTAssertEqual(try files.destinationOfSymbolicLink(atPath: registration.command.path), "missing")
    }
}
