import Foundation
import CinderCore
import CinderStorage

@MainActor enum TerminalUpdate {
    enum Action: String, Sendable { case ready, prepare, install }

    // Only the app's own GitHub lookup supplies the feed and archive URLs.
    struct Selection: Codable, Equatable, Sendable {
        let channel: UpdateChannel
        let installed: String
        let bundle: String
        let tag: String
        let filename: String
        let archiveSize: UInt64?

        init(_ release: ReleaseUpdate, channel: UpdateChannel) {
            self.channel = channel
            installed = Identity.displayVersion
            bundle = Bundle.main.bundleURL.standardizedFileURL.path
            tag = release.tag
            filename = release.filename
            archiveSize = release.archiveSize
        }

        func request(_ action: Action) throws -> [String] {
            ["_update", action.rawValue, String(decoding: try JSONEncoder().encode(self), as: UTF8.self)]
        }
    }

    static func run(checkOnly: Bool, store: SettingsStore = SettingsStore(), input: TerminalInput = TerminalInput(),
                    check: UpdateCheck? = nil, supported: Bool? = nil,
                    startApp: () throws -> Void = {
                        try CinderEntry.openInterface(.main, arguments: ["ui"], fromPrompt: true)
                    }) throws {
        let channel = ReleaseLookup().effectiveChannel(try store.loadUpdatePreferences().channel)
        #if CINDER_CLI_ONLY
        input.write("Checking app releases. Update the standalone CLI with its own package.\n")
        #endif
        input.write("Cinder \(Identity.displayVersion)  Checking \(channel.rawValue)…\n")
        let lookup = check ?? UpdateCheck()
        lookup.check(channel)
        let deadline = ProcessInfo.processInfo.systemUptime + 30
        while lookup.state == .checking {
            try wait(until: deadline)
        }
        guard case .result(let result) = lookup.state else {
            throw CinderError.audio("Could not check GitHub. Try again later.")
        }
        switch result {
        case .current: input.write("No newer release found.\n")
        case .noRelease: input.write("No releases on this channel yet.\n")
        case .incompatible: input.write("No disk image for this Mac.\n")
        case .available(let release):
            input.write("Available  \(release.displayVersion)\n\(release.page.absoluteString)\n")
            guard !checkOnly else { return }
            guard release.archiveSize != nil, supported ?? UpdateInstaller.supportsCurrentBundle else {
                #if !CINDER_CLI_ONLY
                input.write("Manual installation required. Download \(release.filename) from the release page.\n")
                #endif
                return
            }

            let selection = Selection(release, channel: channel)
            let state = try CinderEntry.preferenceRequest(selection.request(.ready), store: store) { "closed" }
            guard state == "closed" || state == "ready" else { throw CinderError.audio("Cinder is unavailable.") }
            let question = "Install \(release.displayVersion) and reopen Cinder? [y/N]"
            guard let answer = try? input.ask(question), ["y", "yes"].contains(answer.lowercased()) else {
                input.write("Update deferred.\n")
                return
            }

            let port = store.directory.appendingPathComponent("Terminal")
            if state == "closed" {
                try startApp()
                let launchDeadline = ProcessInfo.processInfo.systemUptime + 12
                while try TerminalPort.sendIfRunning(selection.request(.ready), directory: port) == nil {
                    try wait(until: launchDeadline)
                }
            }
            let prepare = try selection.request(.prepare)
            let install = try selection.request(.install)
            let verifyDeadline = ProcessInfo.processInfo.systemUptime + 30
            var reply = try TerminalPort.send(prepare, directory: port)
            while reply == "checking" {
                try wait(until: verifyDeadline)
                reply = try TerminalPort.send(install, directory: port)
            }
            guard reply == "installing" else { throw CinderError.audio("Could not start the update.") }
            input.write("Update started. Follow progress or cancel in Cinder.\n")
        }
    }

    private static func wait(until deadline: TimeInterval) throws {
        guard ProcessInfo.processInfo.systemUptime < deadline else {
            throw CinderError.audio("Update request timed out. Check Cinder before retrying.")
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.15))
    }
}

extension AppModel {
    func handleTerminalUpdate(_ action: TerminalUpdate.Action, selection: TerminalUpdate.Selection) throws -> String {
        guard !updateBusy, sessionRecorder == nil, quickSessionDefaults == nil, updates.transfer != .downloading else {
            updates.terminalSelection = nil
            throw CinderError.audio("Cinder is busy. Wait for playback, schedules and downloads to finish before installing.")
        }
        guard selection.channel == updateChannel, selection.installed == Identity.displayVersion,
              selection.bundle == Bundle.main.bundleURL.standardizedFileURL.path,
              selection.archiveSize != nil, updateInstaller.supported else {
            throw CinderError.audio("Check the running app and update channel in Settings → Updates.")
        }
        switch action {
        case .ready: return "ready"
        case .prepare:
            if updates.state != .checking {
                updates.check(updateChannel)
            }
            updates.terminalSelection = selection
            return "checking"
        case .install:
            guard updates.terminalSelection == selection else {
                throw CinderError.audio("The update check changed. Run cinder update again.")
            }
            if updates.state == .checking { return "checking" }
            updates.terminalSelection = nil
            guard let release = updates.available,
                  TerminalUpdate.Selection(release, channel: updateChannel) == selection else {
                throw CinderError.audio("Could not verify the selected release. Run cinder update again.")
            }
            installUpdate(release)
            guard installingUpdate else { throw CinderError.audio("Could not start the update. Check Cinder.") }
            return "installing"
        }
    }
}
