import SwiftUI
import CinderCore
import CinderPlatform

struct RootView: View {
    @ObservedObject var model: AppModel
    @State private var scheduling = false
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.legibilityWeight) private var legibilityWeight
    private let tabs = ["Quick Play", "Music", "Output", "Settings"]
    @FocusState private var focusedTab: Int?

    var body: some View {
        VStack(spacing: model.error == nil ? 12 : 8) {
            // Equal side columns reserve space for the controls and keep the tabs centered.
            HStack(spacing: 12) {
                HStack(spacing: 4) {
                    Image(nsImage: NSApplication.shared.applicationIconImage)
                        .resizable().frame(width: 40, height: 40).accessibilityHidden(true)
                    Text(Identity.name).font(.title2.weight(.semibold)).lineLimit(1)
                    CompactPlayerButton(model: model).padding(.leading, 8)
                }.frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

                navigation

                HStack(spacing: 8) {
                    if model.tab == 0 {
                        EarphoneButton(model: model)
                        Button { scheduling = true } label: { Label(model.t("Schedule"), systemImage: "calendar") }
                    } else {
                        Text("v\(Identity.version)").font(.callout).foregroundStyle(.secondary)
                        InfoHint(summary: model.t("Development tooltip"), text: model.t("Development help"))
                    }
                }
                .controlSize(.large)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing)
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
        .sheet(isPresented: $scheduling) {
            DetailSheet(title: model.t("Schedule"), done: model.t("Done")) { ScheduleView(model: model) }
        }
        .padding(.horizontal, 28).padding(.vertical, model.error == nil ? 16 : 10)
        .background(model.customTheme.map { Color(hex: $0.colors["window.background"]!) } ?? Color(nsColor: .windowBackgroundColor))
        .foregroundStyle(model.customTheme.map { Color(hex: $0.colors["text.primary"]!) } ?? Color.primary)
        .tint(model.customTheme.map { Color(hex: $0.colors["accent"]!) } ?? Color.accentColor)
        .buttonStyle(PlaybackButtonStyle())
        .environment(\.cinderTheme, model.customTheme)
        .environment(\.colorScheme, model.customTheme.map { $0.prefersDark ? .dark : .light } ?? systemColorScheme)
    }

    @ViewBuilder private var navigation: some View {
        if #available(macOS 26, *) {
            let emphasizeSelection = contrast == .increased || differentiateWithoutColor ||
                legibilityWeight == .bold || model.customTheme?.id == "high-contrast"
            // A segmented picker paints its own track, which shows through the glass.
            HStack(spacing: 0) {
                ForEach(tabs.indices, id: \.self) { index in
                    let selected = model.tab == index
                    Button {
                        model.tab = index
                    } label: {
                        Text(model.t(tabs[index]))
                            .font(selected ? .body.bold() : .body)
                            .underline(selected && emphasizeSelection)
                            .foregroundStyle(.primary)
                            .frame(minWidth: 76, minHeight: 36)
                            .padding(.horizontal, 8)
                            .background {
                                if selected {
                                    Capsule().inset(by: 3).fill(Color(white: 0.65, opacity: 0.34))
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .focused($focusedTab, equals: index)
                    .accessibilityIdentifier("main-tab-\(index)")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .fixedSize()
            .background { NavigationGlass() }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(model.t("Navigation"))
            .onMoveCommand { direction in
                guard let current = focusedTab, direction == .left || direction == .right else { return }
                let next = current + (direction == .left ? -1 : 1)
                guard tabs.indices.contains(next) else { return }
                model.tab = next
                focusedTab = next
            }
        } else {
            Picker(model.t("Navigation"), selection: $model.tab) {
                ForEach(tabs.indices, id: \.self) { index in
                    Text(model.t(tabs[index])).tag(index)
                }
            }.pickerStyle(.segmented).labelsHidden().controlSize(.large).fixedSize().padding(4)
        }
    }
}

/// Keep the text outside the material so it follows the window appearance.
@available(macOS 26, *)
private struct NavigationGlass: NSViewRepresentable {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func makeNSView(context: Context) -> NSGlassEffectView {
        let glass = NSGlassEffectView()
        glass.style = .regular
        glass.cornerRadius = 18
        return glass
    }

    func updateNSView(_ glass: NSGlassEffectView, context: Context) {
        if #available(macOS 27, *) {
            let interactive = !reduceMotion && !reduceTransparency
            if glass.effectIsInteractive != interactive {
                glass.effectIsInteractive = interactive
            }
        }
    }
}

private struct PlaybackBar: View {
    @ObservedObject var model: AppModel
    @State private var hoveringOutput = false

    var body: some View {
        HStack(spacing: 12) {
            Label(model.playbackStatus, systemImage: model.playbackSymbol).font(.headline).frame(maxWidth: .infinity, alignment: .leading)
            PlaybackButtons(model: model)
            Button { model.tab = 2 } label: {
                VStack(alignment: .trailing, spacing: 2) {
                    Label(model.device?.name ?? model.t("Select output"), systemImage: "speaker.wave.2")
                        .lineLimit(1).truncationMode(.middle)
                    if model.audiophile, let summary = model.outputSummary {
                        Text(summary).font(.callout).monospacedDigit().lineLimit(1)
                    }
                }
                .frame(minWidth: 108, minHeight: 36, alignment: .trailing)
                .padding(.horizontal, 8)
                .background(Color.primary.opacity(hoveringOutput ? 0.09 : 0), in: RoundedRectangle(cornerRadius: 9))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hoveringOutput = $0 }
            .help(model.t("Output details"))
            .accessibilityHint(model.t("Output details"))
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
            }.labelStyle(.iconOnly).controlSize(.large).help(model.t("Refresh"))
        }.disabled(model.isLocked)
    }
}

struct Panel<Content: View, Accessory: View>: View {
    @Environment(\.cinderTheme) private var theme
    @Environment(\.colorSchemeContrast) private var contrast
    let title: String
    let compact: Bool
    let content: Content
    let accessory: Accessory
    init(title: String, compact: Bool = false, @ViewBuilder accessory: () -> Accessory = { EmptyView() },
         @ViewBuilder content: () -> Content) {
        self.title = title; self.compact = compact; self.accessory = accessory(); self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 12) {
            HStack {
                Text(title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                accessory
            }
            content
        }
        .padding(.horizontal, compact ? 18 : 22)
        .padding(.vertical, compact ? 14 : 22)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: 18)
                .fill(theme.map { Color(hex: $0.colors["control.background"]!) } ?? Color(nsColor: .controlBackgroundColor))
        }
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(contrast == .increased ? Color.primary : Color(nsColor: .separatorColor), lineWidth: contrast == .increased ? 1 : 0.5))
    }
}

@MainActor struct QuickPlayView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 28) {
            VStack(spacing: 12) {
                if let seconds = model.outputCheckSeconds {
                    OutputCheckProgress(model: model, seconds: seconds)
                } else if let result = model.finishedSession {
                    SessionResultView(model: model, record: result)
                } else {
                    CurrentProgressView(model: model)
                }
                if !model.checkingOutput, let issue = model.musicProblem {
                    Label(issue, systemImage: "exclamationmark.triangle").lineLimit(2).help(issue)
                }
                Label(model.t("Run with earphones out of your ears. Start with low system/DAC volume."), systemImage: "earbuds")
                    .font(.callout)
            }
            .frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)

            VStack(spacing: 14) {
                Panel(title: model.t("Burn-in session"), compact: true) {
                    HStack {
                        if model.isLocked {
                            Label(model.device?.name ?? model.t("Select output"), systemImage: "speaker.wave.2")
                                .lineLimit(1).truncationMode(.middle)
                        } else {
                            DevicePicker(model: model)
                        }
                        Spacer()
                        OutputCheckButton(model: model)
                        Button(model.t("Output details")) { model.tab = 2 }
                    }
                    if model.checkingOutput {
                        LabeledContent(model.t("Output check"), value: model.t(model.outputCheck.label))
                    } else if model.isLocked {
                        LabeledContent(model.t("Action"), value: model.t(model.settings.selectedProgram.label))
                    } else {
                        ActionPicker(model: model)
                    }
                    if !model.checkingOutput && model.settings.selectedProgram.usesMusic {
                        HStack {
                            if model.musicProblem != model.musicSummary {
                                Text(model.musicSummary).font(.callout).foregroundStyle(.secondary)
                                    .lineLimit(2).help(model.musicSummary)
                            }
                            Spacer()
                            Button { model.tab = 1 } label: { Label(model.t("Music"), systemImage: "music.note") }
                        }
                    }
                    if !model.checkingOutput {
                        Divider()
                        PlaybackPlanView(model: model)
                    }
                }
                DigitalOutputView(model: model)
            }.frame(maxWidth: .infinity)
        }.frame(maxHeight: .infinity)
    }
}
