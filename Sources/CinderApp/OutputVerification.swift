import Foundation
import CinderCore
import CinderPlatform
import CinderStorage

struct VerifiedOutput: Decodable {
    struct Path: Decodable {
        let device: Double
        let render: Double
        let seconds: Int
    }
    let manufacturer: String
    let name: String
    let connection: String
    let channels: Int
    let system: String
    let paths: [Path]

    func matches(_ output: OutputDevice, _ details: OutputDeviceDetails?) -> Bool {
        output.name == name && output.connectionLabel == connection &&
            manufacturer == details?.manufacturer && channels == details?.outputChannels
    }
}

/// Track only frames rendered in this run. A resumed plan may already have hours of signal.
struct OutputObservation {
    let output: OutputDevice
    let plan: PlaybackRate
    let startSignal: Double
    let check: Bool
    private var renderedSignal = false
    private let initialEvents: Int
    private var events: Int

    init(output: OutputDevice, plan: PlaybackRate, startSignal: Double = 0, check: Bool,
         diagnostics: PlaybackDiagnostics? = nil) {
        self.output = output
        self.plan = plan
        self.startSignal = startSignal
        self.check = check
        initialEvents = Self.total(diagnostics)
        events = initialEvents
    }

    private static func total(_ diagnostics: PlaybackDiagnostics?) -> Int {
        guard let diagnostics else { return 0 }
        return diagnostics.detected + diagnostics.overflow + diagnostics.marks
    }

    mutating func observe(_ sample: AudioSnapshot, diagnostics: PlaybackDiagnostics?) {
        if sample.peakDB.isFinite { renderedSignal = true }
        events = Self.total(diagnostics)
    }

    func finish(_ sample: AudioSnapshot, output current: OutputDevice?, rate: Double?, log: inout OutputPlaybackLog) {
        guard renderedSignal, sample.finished, current == output, rate == plan.device else { return }
        log.record(uid: output.uid, plan: plan, seconds: sample.sound - startSignal,
                   check: check, flagged: events > initialEvents)
    }
}

extension AppModel {
    var verifiedOutput: VerifiedOutput? {
        guard let device else { return nil }
        return verifiedOutputs.first { $0.matches(device, outputDetails) }
    }

    var localOutputChecks: [OutputPlaybackLog.Entry] {
        guard let device else { return [] }
        return outputLog.entries.filter { $0.uid == device.uid }
    }

    func saveObservation(_ observation: OutputObservation, sample: AudioSnapshot) {
        guard !outputLogUnavailable, let device, (try? AudioDevices.validate(device)) != nil else { return }
        var log = outputLog
        observation.finish(sample, output: device, rate: AudioDevices.sampleRate(device), log: &log)
        saveOutputLog(log)
    }

    func clearOutputLog(for uid: String) {
        guard uid == device?.uid, !isLocked else { return }
        var log = outputLog
        log.clear(uid: uid)
        saveOutputLog(log)
    }

    private func saveOutputLog(_ log: OutputPlaybackLog) {
        guard log != outputLog, !outputLogUnavailable else { return }
        do {
            try log.save(to: storage.directory)
            outputLog = log
        } catch { outputLogUnavailable = true }
    }
}
