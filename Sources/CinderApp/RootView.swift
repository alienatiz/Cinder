import SwiftUI
import CinderCore
import CinderPlatform

struct RootView: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var systemColorScheme
    private let tabs = [("Quick Play", "play.circle"), ("Music", "music.note"),
                        ("Output", "speaker.wave.2"), ("Settings", "gearshape")]
    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                HStack(spacing: 4) {
                    Label(Identity.name, systemImage: "flame.fill").font(.title3.weight(.semibold))
                    Spacer()
                    Text("v\(Identity.version)").font(.callout).foregroundStyle(.secondary)
                    InfoHint(text: model.t("Development help"))
                }
                Picker(model.t("Navigation"), selection: $model.tab) {
                    ForEach(tabs.indices, id: \.self) { index in
                        Label(model.t(tabs[index].0), systemImage: tabs[index].1).tag(index)
                    }
                }.pickerStyle(.segmented).labelsHidden().controlSize(.large)
            }
            Divider()
            Group {
                switch model.tab {
                case 1: MusicView(model: model)
                case 2: DeviceView(model: model)
                case 3: SettingsView(model: model)
                default: QuickPlayView(model: model)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            if let error = model.error {
                HStack { Image(systemName: "exclamationmark.triangle"); Text(error).textSelection(.enabled); Spacer(); Button(model.t("Dismiss")) { model.error = nil } }
                    .lineLimit(3).help(error)
            }
            Divider()
            PlaybackBar(model: model)
        }
        .padding(.horizontal, 24).padding(.vertical, 16)
        .background(model.customTheme.map { Color(hex: $0.colors["window.background"]!) } ?? Color(nsColor: .windowBackgroundColor))
        .foregroundStyle(model.customTheme.map { Color(hex: $0.colors["text.primary"]!) } ?? Color.primary)
        .tint(model.customTheme.map { Color(hex: $0.colors["accent"]!) } ?? Color.accentColor)
        .buttonStyle(PlaybackButtonStyle())
        .environment(\.cinderTheme, model.customTheme)
        .environment(\.colorScheme, model.customTheme.map { $0.prefersDark ? .dark : .light } ?? systemColorScheme)
    }
}

private struct PlaybackBar: View {
    @ObservedObject var model: AppModel

    private var status: String {
        if model.planRun?.nextStart != nil { return model.t("Resting between sessions") }
        if model.armed != nil { return model.t("Waiting for scheduled start — no sound") }
        return model.t(model.state.rawValue)
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(status).font(.headline).frame(maxWidth: .infinity, alignment: .leading)
            Button(action: model.performPrimaryPlaybackAction) {
                Label(model.t(model.primaryPlaybackTitle), systemImage: model.state == .playing ? "pause.fill" : "play.fill")
                    .frame(minWidth: 92)
            }
            .buttonStyle(PlaybackButtonStyle(prominent: true))
            .disabled(!model.canPerformPrimaryPlaybackAction)
            Button(action: model.stop) {
                Label(model.t("Stop"), systemImage: "stop.fill").frame(minWidth: 76)
            }.disabled(!model.canStop)
            Label(model.device?.name ?? model.t("Select output"), systemImage: "speaker.wave.2")
                .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }.controlSize(.large).fixedSize(horizontal: false, vertical: true).layoutPriority(1)
    }
}

struct DevicePicker: View {
    @ObservedObject var model: AppModel
    var body: some View {
        HStack {
            Picker(model.t("Output device"), selection: Binding(get: { model.selectedUID }, set: { model.selectOutput($0) })) {
                Text(model.t("Select output")).tag("")
                ForEach(model.devices) { device in Text(device.name).tag(device.uid) }
            }
            Button(action: model.refreshDevices) {
                Label(model.t("Refresh"), systemImage: "arrow.clockwise")
            }.labelStyle(.iconOnly).help(model.t("Refresh"))
        }.disabled(model.isLocked)
    }
}

struct Panel<Content: View>: View {
    @Environment(\.cinderTheme) private var theme
    let title: String
    let compact: Bool
    let content: Content
    init(title: String, compact: Bool = false, @ViewBuilder content: () -> Content) {
        self.title = title; self.compact = compact; self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 12) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            content
        }.padding(compact ? 16 : 22).frame(maxWidth: .infinity, alignment: .topLeading)
            .background {
                RoundedRectangle(cornerRadius: 12)
                    .fill(theme.map { Color(hex: $0.colors["control.background"]!) } ?? Color(nsColor: .controlBackgroundColor))
            }
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
    }
}

@MainActor struct QuickPlayView: View {
    @ObservedObject var model: AppModel
    @State private var scheduling = false
    var body: some View {
        VStack(spacing: 14) {
            HStack {
                DevicePicker(model: model)
                Button(model.t("Output details")) { model.tab = 2 }
                Button { scheduling = true } label: { Label(model.t("Schedule"), systemImage: "calendar") }
                if model.armed != nil { Button(model.t("Cancel Schedule"), action: model.cancelSchedule) }
                Spacer()
                if model.settings.selectedProgram.usesMusic {
                    Text(model.musicSummary).foregroundStyle(.secondary).lineLimit(1)
                    Button(model.t("Music")) { model.tab = 1 }
                }
            }
            PlaybackPlanView(model: model)
            if let issue = model.musicProblem { Text(issue).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
            HStack(alignment: .top, spacing: 16) {
                CurrentProgressView(model: model)
                VStack(spacing: 12) {
                    DigitalOutputView(model: model)
                    GainPresetView(model: model)
                }
            }
            Label(model.t("Run with earphones out of your ears. Start with low system/DAC volume."), systemImage: "earbuds")
                .font(.callout)
        }
        .sheet(isPresented: $scheduling) {
            DetailSheet(title: model.t("Schedule"), done: model.t("Done")) { ScheduleView(model: model) }
        }
    }
}
