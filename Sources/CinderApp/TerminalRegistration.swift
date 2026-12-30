import Foundation

struct TerminalRegistration {
    enum Status {
        case available, registered, notExecutable, occupied, unavailable

        var canRemove: Bool { self == .registered || self == .notExecutable }
    }

    let home: URL
    let executable: URL?
    var command: URL { home.appendingPathComponent(".local/bin/cinder") }

    static var current: Self {
        Self(home: FileManager.default.homeDirectoryForCurrentUser, executable: Bundle.main.executableURL)
    }

    private var quotedPath: String? {
        guard let executable, executable.isFileURL,
              FileManager.default.isExecutableFile(atPath: executable.path) else { return nil }
        return "'" + executable.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    var promptCommand: String? {
        guard let quotedPath, quotedPath.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        return quotedPath + " cli"
    }

    private var launcher: Data? {
        guard let quotedPath else { return nil }
        return Data("#!/bin/sh\n# Cinder CLI launcher\nexec \(quotedPath) \"$@\"\n".utf8)
    }

    var status: Status {
        guard let launcher else { return .unavailable }
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: command.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular,
                  attributes[.ownerAccountID] as? UInt32 == geteuid(),
                  attributes[.size] as? Int == launcher.count,
                  try Data(contentsOf: command) == launcher else { return .occupied }
            return FileManager.default.isExecutableFile(atPath: command.path) ? .registered : .notExecutable
        } catch let error as NSError {
            return error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError
                ? .available : .unavailable
        }
    }

    func register() throws {
        guard status == .available, let launcher else { throw CocoaError(.fileWriteFileExists) }
        let files = FileManager.default
        let bin = command.deletingLastPathComponent()
        try files.createDirectory(at: bin, withIntermediateDirectories: true,
                                  attributes: [.posixPermissions: 0o700])
        let temporary = bin.appendingPathComponent(".cinder-" + UUID().uuidString)
        try launcher.write(to: temporary, options: .withoutOverwriting)
        defer { try? files.removeItem(at: temporary) }
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: temporary.path)
        // Linking publishes the complete executable only if the name is still unused.
        try files.linkItem(at: temporary, to: command)
    }

    func unregister() throws {
        guard status.canRemove else { throw CocoaError(.fileWriteNoPermission) }
        guard unlink(command.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }
}
