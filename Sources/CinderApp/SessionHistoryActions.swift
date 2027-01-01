import AppKit
import UniformTypeIdentifiers
import CinderCore
import CinderStorage

extension AppModel {
    func loadSessionHistory() {
        do {
            sessionHistory = try SessionHistoryStore(directory: storage.directory).load()
            if sessionHistory.recoverInterrupted() {
                if sessionHistory.records.first?.outcome == .interrupted { finishedSession = sessionHistory.records.first }
                saveSessionHistory()
            }
        } catch {
            historyWritable = false
            historyError = t("Session history could not be loaded. The existing file has been preserved.")
        }
    }
    func beginSessionRecord(now: Date = Date(), uptime: Double = ProcessInfo.processInfo.systemUptime) {
        guard sessionRecorder == nil else { return }
        finishedSession = nil
        sessionRecorder = SessionRecorder(settings: runSettings, outputName: device?.name ?? t("Unknown output"),
                                          now: now, uptime: uptime, earphone: activeEarphone, goalDuration: goalTiming?.sessionSeconds)
        updateSessionRecord(snapshot: AudioSnapshot(), now: now, uptime: uptime, force: true)
    }
    private var recordingPhase: SessionPhase {
        if planRun?.nextStart != nil { return .resting }
        if state == .paused { return .paused }
        if state == .preparing || state == .idle { return .preparing }
        return .playing
    }
    func updateSessionRecord(snapshot: AudioSnapshot, now: Date = Date(), uptime: Double = ProcessInfo.processInfo.systemUptime,
                             force: Bool = false, markGap: Bool = false) {
        guard sessionRecorder != nil else { return }
        collectDiagnostics()
        sessionRecorder?.update(snapshot: snapshot, phase: recordingPhase, gain: settings.gainDB, now: now, uptime: uptime,
                                restUntil: planRun?.nextStart)
        if markGap { sessionRecorder?.markGap(rate: renderSampleRate) }
        guard force || uptime - lastHistorySave >= 5 else { return }
        lastHistorySave = uptime
        if let record = sessionRecorder?.record { sessionHistory.upsert(record); saveSessionHistory() }
        widgetPublisher?.checkpoint(self, now: now)
    }
    func finishSessionRecord(_ outcome: SessionOutcome, snapshot: AudioSnapshot? = nil, now: Date = Date(), uptime: Double = ProcessInfo.processInfo.systemUptime) {
        guard sessionRecorder != nil else { return }
        updateSessionRecord(snapshot: snapshot ?? AudioSnapshot(), now: now, uptime: uptime)
        sessionRecorder?.finish(outcome, at: now)
        if let record = sessionRecorder?.record {
            sessionHistory.upsert(record)
            if outcome != .appQuit { finishedSession = record }
            notificationTask = Task { [weak self] in await self?.deliverSessionNotification(record) }
        }
        restoreRate()
        sessionRecorder = nil; saveSessionHistory()
        if !state.locksSettings { restoreQuickSessionDefaults() }
    }
    func saveSessionHistory() {
        guard historyWritable else { return }
        historyWriter.save(sessionHistory) { [weak self] saved in
            Task { @MainActor [weak self] in
                self?.historyError = saved ? nil : self?.t("Session history could not be saved. Recent progress remains available until the app quits.")
            }
        }
    }
    func linkSessions(_ records: [SessionRecord], to profile: EarphoneProfile) throws {
        guard earphones.profiles.contains(profile) else {
            throw CinderError.audio("Review the selected sessions and profile.")
        }
        try editSessionLinks(records) { try $0.linkSessions($1, to: profile.id) }
    }

    func unlinkSessions(_ records: [SessionRecord], from profileID: UUID) throws {
        try editSessionLinks(records) { try $0.unlinkSessions($1, from: profileID) }
    }

    private func editSessionLinks(_ records: [SessionRecord],
                                  edit: (inout SessionHistory, Set<UUID>) throws -> Void) throws {
        let ids = Set(records.map(\.id))
        guard canChangeEarphones, !musicTransport.busy,
              sessionHistory.records.filter({ ids.contains($0.id) }) == records else {
            throw CinderError.audio("Review the selected sessions and profile.")
        }
        var updated = sessionHistory
        try edit(&updated, ids)
        // Commit records and totals together before updating the result or widgets.
        do { try historyWriter.saveAndWait(updated) }
        catch { throw CinderError.audio("Could not save the links. No changes were made.") }
        sessionHistory = updated
        historyError = nil
        if let id = finishedSession?.id, ids.contains(id) {
            finishedSession = updated.records.first { $0.id == id }
        }
        widgetPublisher?.changed(self)
    }

    func sessionSummary(_ record: SessionRecord, includeDiagnostics: Bool = true) -> String {
        var fields = [
            t("Session history"),
            t("Started") + ": " + sessionDate(record.startedAt, time: .standard),
            t("Last recorded") + ": " + sessionDate(record.updatedAt, time: .standard),
            t("Result") + ": " + t(record.outcome.label),
            t("Output device") + ": " + record.outputName,
            t("Action") + ": " + t(record.settings.selectedProgram.label),
            t("Session time") + ": " + Cycle.time(record.elapsedSeconds),
            t("Signal stages") + ": " + Cycle.time(record.signalSeconds),
            t("Cycle rests") + ": " + Cycle.time(record.cycleRestSeconds),
            t("Between sessions") + ": " + Cycle.time(record.betweenRestSeconds),
            t("Paused time") + ": " + Cycle.time(record.pausedSeconds),
            t("Preparation time") + ": " + Cycle.time(record.preparingSeconds),
            t("App gain range") + ": " + GainPolicy.display(record.minimumGainDB) + " … " + GainPolicy.display(record.maximumGainDB),
            String(format: t("%d of %d sessions completed"), record.completedSessions, record.plannedSessions),
            t("Recorded signal time describes app playback, not measured headphone output.")
        ]
        if let name = record.earphoneName { fields.insert(t("Earphones") + ": " + name, at: 4) }
        if let reason = record.previousOutcome {
            fields.append(t("Resumed after") + ": " + t(reason.label) + (record.previousOutput.map { " (" + $0 + ")" } ?? ""))
        }
        if includeDiagnostics, let log = record.diagnostics {
            fields.append(t("Playback diagnostics"))
            fields.append(contentsOf: diagnosticSummary(log))
            fields.append(t("Diagnostic details"))
            for event in log.recent {
                fields.append([event.position, t(event.kind.label), diagnosticDetail(event)].filter { !$0.isEmpty }.joined(separator: ", "))
            }
        }
        return fields.joined(separator: "\n") + "\n"
    }
    func copySessionSummary(_ record: SessionRecord) {
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(sessionSummary(record), forType: .string)
    }
    func exportSessionSummary(_ record: SessionRecord) {
        let panel = NSSavePanel(); panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "Cinder-session-" + record.id.uuidString.prefix(8) + ".txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try sessionSummary(record).write(to: url, atomically: true, encoding: .utf8) }
        catch { self.error = t("Could not export the session summary.") }
    }
}
