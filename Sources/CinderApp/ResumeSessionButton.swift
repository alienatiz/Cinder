import SwiftUI
import CinderCore
import CinderPlatform

extension AppModel {
    func resumeProblem(_ record: SessionRecord) -> String? {
        if device == nil { return t("Select an output device first.") }
        if !historyWritable || !sessionHistory.records.contains(record) { return t("Invalid session record.") }
        let original = earphones.profiles.first { $0.id == record.earphoneID }
        if original?.id != activeEarphone?.id {
            return t("Select the original earphone profile first.") + " " + (original?.name ?? t("No profile"))
        }
        if let duration = record.goalDuration {
            guard let original else { return t("Select the original earphone profile first.") }
            let remaining = PlaybackTiming.signalTime(elapsed: duration, program: record.settings.selectedProgram) - record.signalSeconds
            if abs(original.targetSeconds - original.signalSeconds - remaining) > 0.001 {
                return t("Goal changed")
            }
        }
        return musicProblem(for: record.settings)
    }

    func resumeSession(_ record: SessionRecord, confirmedOutput: OutputDevice, gain: Double, now: Date = Date()) {
        guard !isLocked, sessionRecorder == nil, device == confirmedOutput, gain == settings.gainDB,
              let resume = SessionResume(record, now: now) else { return }
        if let problem = resumeProblem(record) { error = problem; return }
        var restored = record.settings
        restored.gainDB = settings.gainDB
        restored.resetGainDB = settings.resetGainDB
        restored.keepAwake = settings.keepAwake
        goalSelected = record.goalDuration != nil
        settings = restored
        planRun = restored.selectedPlan.mode == .split40 ? resume.run : nil
        repeatAnchor = nil
        repeatRemaining = 0
        finishedSession = nil
        error = nil
        tab = 0
        sessionRecorder = SessionRecorder(resuming: resume, outputName: confirmedOutput.name, now: now,
                                          uptime: ProcessInfo.processInfo.systemUptime)
        updateSessionRecord(snapshot: resume.snapshot, now: now, force: true)
        if let next = resume.run.nextStart {
            state = .idle
            snapshot = AudioSnapshot()
            armed = next
            scheduleMessage = t("Resting between sessions")
            armScheduleTimer()
        } else {
            startCurrentSession(from: resume.snapshot)
        }
    }
}

struct ResumeSessionButton: View {
    @ObservedObject var model: AppModel
    let record: SessionRecord
    @State private var showing = false

    var body: some View {
        if let resume = SessionResume(record, now: .now) {
            Button { showing = true } label: {
                Label(model.t("Continue plan…"), systemImage: "play.circle")
            }
            .disabled(model.isLocked)
            .popover(isPresented: $showing) {
                VStack(alignment: .leading, spacing: 12) {
                    Label(model.t("Continue plan…"), systemImage: "play.circle").font(.title3.weight(.semibold))
                    LabeledContent(model.t("Action"), value: model.t(record.settings.selectedProgram.label))
                    LabeledContent(model.t("Remaining session time"), value: Cycle.time(ceil(resume.remainingSeconds)))
                    if resume.run.sessions.count > 1 {
                        Text(String(format: model.t("%d of %d sessions completed"), resume.run.completedSessions, resume.run.sessions.count))
                        if let date = resume.run.nextStart {
                            LabeledContent(model.t("Next session"), value: model.sessionDate(date, time: .standard))
                        }
                    }
                    Divider()
                    LabeledContent(model.t("Earphones"), value: model.activeEarphone?.name ?? model.t("No profile")).lineLimit(2)
                    LabeledContent(model.t("Output device"), value: model.device?.name ?? model.t("Select output")).lineLimit(2)
                    LabeledContent(model.t("App gain"), value: GainPolicy.display(model.settings.gainDB))
                    if record.settings.selectedProgram.usesMusic {
                        Text(record.settings.selectedMusicSource == .preset ? record.settings.selectedMusicPreset.label :
                             model.t("Continue with the current music selection."))
                    }
                    Text(model.t("Resume plan help")).font(.callout).foregroundStyle(.secondary)
                    let issue = model.resumeProblem(record)
                    if let issue { Label(issue, systemImage: "exclamationmark.triangle").font(.callout) }
                    HStack {
                        Button(model.t("Cancel")) { showing = false }.keyboardShortcut(.cancelAction)
                        Spacer()
                        Button(model.t("Continue plan")) {
                            guard let output = model.device else { return }
                            showing = false
                            model.resumeSession(record, confirmedOutput: output, gain: model.settings.gainDB)
                        }.disabled(model.isLocked || issue != nil)
                    }
                }
                .monospacedDigit().padding(20).frame(width: 408)
                .fixedSize(horizontal: false, vertical: true)
            }
            .onChange(of: model.selectedUID) { _, _ in showing = false }
            .onChange(of: model.settings.gainDB) { _, _ in showing = false }
            .onChange(of: record.id) { _, _ in showing = false }
            .onChange(of: model.isLocked) { _, locked in if locked { showing = false } }
        }
    }
}
