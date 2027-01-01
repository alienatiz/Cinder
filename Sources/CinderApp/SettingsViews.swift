import SwiftUI
import AppKit
import CinderCore
import CinderPlatform

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @State private var category: Category? = .playback

    private enum Category: String, CaseIterable {
        case playback = "Playback & Presets"
        case earphones = "Earphone profiles"
        case appearance = "Language & Appearance"
        case terminal = "Terminal"
        case updates = "Updates"
        case notifications = "Notifications"
        case history = "Session history"
        case about = "About Cinder"

        var symbol: String {
            switch self {
            case .playback: "play.circle"
            case .earphones: "headphones"
            case .appearance: "paintpalette"
            case .terminal: "terminal"
            case .updates: "arrow.down.circle"
            case .notifications: "bell"
            case .history: "clock.arrow.circlepath"
            case .about: "info.circle"
            }
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            List(Category.allCases, id: \.self, selection: $category) { item in
                HStack {
                    Label(model.t(item.rawValue), systemImage: item.symbol)
                    if item == .terminal && TerminalPrompt.isPreview {
                        Spacer(minLength: 4)
                        Text(verbatim: "Preview")
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(.quaternary, in: Capsule())
                            .fixedSize()
                            .help(model.t("CLI preview notice"))
                    }
                }
                .padding(.vertical, 6)
                .background {
                    if item == .about {
                        InfoHelpTag(text: model.t("About Cinder help")).allowsHitTesting(false)
                    }
                }
            }
            .listStyle(.inset).scrollContentBackground(.hidden)
            .frame(width: 228).accessibilityLabel(model.t("Settings"))
            .onChange(of: category) { old, new in
                if new == nil { category = old ?? .playback }
            }
            Divider()
            Group {
                switch category ?? .playback {
                case .playback: PlaybackSettingsView(model: model)
                case .earphones:
                    EarphoneProfilesView(model: model)
                        .padding(22).frame(maxWidth: 560, alignment: .leading)
                        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 18))
                case .appearance: appearance
                case .terminal: TerminalSettingsView(model: model)
                case .updates: UpdateSettingsView(model: model, updates: model.updates)
                case .notifications: NotificationSettingsView(model: model)
                case .history: SessionHistoryView(model: model) { category = .earphones }
                case .about: AboutView(model: model)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .onChange(of: model.editingTheme, initial: true) { _, editing in
            if editing { category = .appearance }
        }
        .onChange(of: model.openUpdateSettings, initial: true) { _, requested in
            if requested {
                category = .updates
                model.openUpdateSettings = false
            }
        }
        .sheet(isPresented: $model.editingTheme) {
            DetailSheet(title: model.t("Theme Editor"), done: model.t("Done")) { ThemeEditorView(model: model) }
        }
    }

    private var appearance: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 16) {
                Panel(title: model.t("Language")) {
                    Picker(model.t("Language"), selection: $model.language) {
                        Text("English").tag("en")
                        Text("한국어").tag("ko")
                        Text("日本語").tag("ja")
                    }.pickerStyle(.radioGroup).labelsHidden()
                    Text(model.t("UI settings are saved automatically.")).font(.callout).foregroundStyle(.secondary)
                }
                Panel(title: model.t("Menu bar")) {
                    Picker(model.t("During playback"), selection: $model.menuBarDisplay) {
                        ForEach(MenuBarDisplay.allCases, id: \.self) { mode in
                            Text(model.t(mode.label)).tag(mode)
                        }
                    }
                    .onChange(of: model.menuBarDisplay) { _, _ in model.saveUI() }
                    Text(model.t("Menu bar timing help")).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Panel(title: model.t("Appearance")) {
                Picker(model.t("Theme"), selection: Binding(get: { model.themeState.choice }, set: { model.chooseTheme($0) })) {
                    Text(model.t("System")).tag("system")
                    Text(model.t("Light")).tag("light")
                    Text(model.t("Dark")).tag("dark")
                    ForEach(model.themes) { theme in Text(theme.name).tag(theme.id) }
                    if model.themeState.customPalette != nil { Text(model.t("Custom")).tag("custom") }
                }
                Button(model.t("Theme Editor")) { model.editingTheme = true }
                Divider()
                Toggle(model.t("Needle meter"), isOn: $model.needle)
                HStack(spacing: 4) {
                    Toggle(model.t("Audiophile details"), isOn: $model.audiophile)
                        .onChange(of: model.audiophile) { _, _ in model.saveTheme() }
                    InfoHint(summary: model.t("Audio details tooltip"), text: model.t("Audio details help"))
                }
                Text(model.t("Meter style changes visualization only. Values remain digital dBFS."))
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

struct PlaybackSettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Panel(title: model.t("Playback")) {
                DurationPicker(model: model)
                Divider()
                HStack {
                    Toggle(model.t("Keep Mac awake during playback"), isOn: $model.settings.keepAwake)
                    Spacer()
                    Button(model.t("Save settings"), action: model.save)
                }.disabled(model.isLocked)
            }
            Panel(title: model.t("Presets")) {
                if !model.presets.isEmpty {
                    HStack {
                        Picker(model.t("Preset"), selection: $model.presetSelection) {
                            Text(model.t("Select preset")).tag("")
                            ForEach(model.presets) { preset in Text(preset.id).tag(preset.id) }
                        }.labelsHidden().frame(maxWidth: 310, alignment: .leading)
                        let selected = model.presets.first { $0.id == model.presetSelection }
                        Button(model.t("Apply")) {
                            if let selected { model.applyPreset(selected) }
                        }.disabled(selected == nil)
                    }
                }
                HStack {
                    TextField(model.t("Preset name"), text: $model.presetName).frame(maxWidth: 310)
                    Button(model.t("Save As"), action: model.saveNamedPreset)
                    Spacer()
                    Button(model.t("Import…"), action: model.importPreset)
                    Button(model.t("Export…"), action: model.exportPreset)
                }
            }.disabled(model.isLocked)
            if !model.message.isEmpty {
                Text(model.message).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
    }
}

struct ScheduleView: View {
    @ObservedObject var model: AppModel
    @State private var presets = false
    var body: some View {
        VStack(spacing: 18) {
            Picker(model.t("Schedule"), selection: $presets) {
                Text(model.t("Schedule")).tag(false)
                Text(model.t("Scheduling Preset")).tag(true)
            }.pickerStyle(.segmented)
            if !presets { Panel(title: model.t("Schedule"), compact: true) {
                HStack(alignment: .top, spacing: 28) {
                    VStack(alignment: .leading, spacing: 10) {
                        DatePicker(model.t("Start date"), selection: $model.scheduleDate, displayedComponents: .date).datePickerStyle(.graphical)
                        DatePicker(model.t("Start time"), selection: $model.scheduleDate, displayedComponents: .hourAndMinute)
                    }.disabled(model.isLocked)
                    VStack(alignment: .leading, spacing: 12) {
                        Picker(model.t("Execution"), selection: Binding(get: { !model.goalSelected && model.repeatDays > 0 }, set: { repeating in
                            model.repeatDays = repeating ? 1 : 0
                            model.sessionCount = repeating ? max(2, model.sessionCount) : 1
                        })) {
                            Text(model.t("Once")).tag(false)
                            Text(model.t("Repeat")).tag(true)
                        }.pickerStyle(.segmented).disabled(model.isLocked || model.goalSelected)
                        if !model.goalSelected && model.repeatDays > 0 {
                            LabeledContent(model.t("Interval (days)")) {
                                NumberControl(model: model, title: model.t("Interval (days)"), value: $model.repeatDays, range: 1...365) {
                                    Text(model.repeatDays.formatted()).monospacedDigit().frame(width: 34)
                                }
                            }.disabled(model.isLocked)
                            LabeledContent(model.t("Total runs")) {
                                NumberControl(model: model, title: model.t("Total runs"), value: $model.sessionCount, range: 1...365) {
                                    Text(model.sessionCount.formatted()).monospacedDigit().frame(width: 34)
                                }
                            }.disabled(model.isLocked)
                            Text(model.t("Total runs includes the first run. Interval 1 means every day."))
                        }
                        Text(model.t("Output device") + " " + (model.device?.name ?? model.t("Select output")))
                        Text(model.t("Duration per run") + " " + Cycle.time(ceil(model.plannedTiming?.totalSeconds ?? 0))).monospacedDigit()
                        if !model.goalSelected && model.settings.selectedPlan.mode == .split40 {
                            Text(model.t("Each scheduled run executes the entire 40-hour plan, including its rests."))
                        }
                        Text(model.t(model.settings.selectedProgram.label))
                        if let target = model.armed {
                            Text(model.t("Next scheduled start") + " " + model.sessionDate(target))
                        }
                        if !model.scheduleMessage.isEmpty { Text(model.scheduleMessage) }
                        if model.repeatRemaining > 0 { Text(model.t("Remaining sessions") + " \(model.repeatRemaining)") }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                Divider()
                HStack {
                    Button(model.t("Set Schedule"), action: model.setSchedule).disabled(model.isLocked || model.device == nil || model.musicProblem != nil)
                    Button(model.t("Cancel Schedule"), action: model.cancelSchedule).disabled(model.armed == nil && model.repeatRemaining == 0)
                }
                if let issue = model.musicProblem { Text(issue).foregroundStyle(.orange) }
                if !model.goalSelected && model.repeatDays > 0 && model.settings.planElapsedMinutes >= model.repeatDays * 24 * 60 {
                    Text(model.t("Sessions overlap this interval; conflicting dates will be skipped.")).foregroundStyle(.orange)
                }
                Text(model.t("Keep the app open. Sleeping or closed Macs are not automatically awakened.")).foregroundStyle(.secondary)
                Text(model.t("Late starts over 60 seconds are cancelled. Repeats skip overlapping sessions.")).foregroundStyle(.secondary)
            }
            } else { Panel(title: model.t("Scheduling Preset"), compact: true) {
                HStack {
                    Picker(model.t("Preset"), selection: $model.schedulingPresetSelection) {
                        Text(model.t("Select preset")).tag("")
                        ForEach(model.schedulingPresets) { preset in
                            Text(model.schedulingTitle(preset)).tag(preset.id)
                        }
                    }
                    TextField(model.t("Preset name"), text: $model.schedulingPresetName)
                }
                HStack {
                    Button(model.t("Apply")) { if let preset = model.schedulingPresets.first(where: { $0.id == model.schedulingPresetSelection }) { model.applySchedulingPreset(preset) } }
                    Button(model.t("Save As"), action: model.saveSchedulingPreset)
                    Button(model.t("Export…"), action: model.exportSchedulingPreset)
                    Button(model.t("Import…"), action: model.importSchedulingPreset)
                }
                Text(model.t("Saves local time and repetition only. Playback settings stay unchanged."))
            }.disabled(model.isLocked)
            }
        }.environment(\.locale, Locale(identifier: model.language))
    }
}

struct ThemeEditorView: View {
    @ObservedObject var model: AppModel
    @State private var hexColor = "#E3AD59"
    var body: some View {
        HStack(alignment: .top, spacing: 22) {
            Panel(title: model.t("Theme files")) {
                Text(model.t("Choose a theme in Language & Appearance. Edit its colors here."))
                HStack { Button(model.t("Import…"), action: model.importTheme); Button(model.t("Export…"), action: model.exportTheme) }
                Text(model.t("Theme colors are saved automatically. Native controls follow macOS appearance."))
            }
            Panel(title: model.t("Theme Editor")) {
                Picker(model.t("Color"), selection: $model.colorToken) { ForEach(ThemeDocument.tokens, id: \.self) { Text($0).tag($0) } }
                    .onChange(of: model.colorToken) { _, _ in refreshColor() }
                ColorPicker(model.t("Color"), selection: Binding(get: { Color(hex: hexColor) }, set: { color in
                    guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
                    model.editColor(String(format: "#%02X%02X%02X", Int((rgb.redComponent * 255).rounded()), Int((rgb.greenComponent * 255).rounded()), Int((rgb.blueComponent * 255).rounded())))
                }), supportsOpacity: false)
                HStack { TextField("#RRGGBB", text: $hexColor); Button(model.t("Apply")) { model.editColor(hexColor) } }
            }
        }
        .onChange(of: model.effectiveTheme?.colors, initial: true) { _, _ in refreshColor() }
    }
    private func refreshColor() {
        hexColor = model.effectiveTheme?.colors[model.colorToken] ?? "#E3AD59"
    }
}

struct HistoryView: View {
    @ObservedObject var model: AppModel
    @State private var selected = Identity.version

    var body: some View {
        if let release = model.releases.first(where: { $0.version == selected }) ?? model.releases.first {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    if model.releases.count > 1 {
                        Picker(model.t("Version"), selection: $selected) {
                            ForEach(model.releases) { item in Text(item.version).tag(item.version) }
                        }.fixedSize()
                    } else {
                        Text("Cinder \(release.version)").font(.title2.weight(.semibold))
                            .accessibilityAddTraits(.isHeader)
                    }
                    Spacer()
                    let ref = release.version.contains("-") ? "dev" : "v\(release.version)"
                    if let url = URL(string: "https://github.com/alienatiz/Cinder/blob/\(ref)/RELEASE-NOTES.md") {
                        Link(destination: url) {
                            Label(model.t("Full release notes (English)"), systemImage: "arrow.up.right")
                        }
                    }
                }
                Divider()
                ReleaseSummary(entries: release.changes[model.language] ?? release.changes["en"] ?? [])
            }.textSelection(.enabled)
        } else {
            Text(model.t("Version history could not be loaded. Rebuild the app with its resources."))
        }
    }
}

struct ReleaseSummary: View {
    let entries: [Release.Change]

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 32, verticalSpacing: 18) {
            ForEach(Array(stride(from: 0, to: entries.count, by: 2)), id: \.self) { start in
                GridRow {
                    ForEach(start..<min(start + 2, entries.count), id: \.self) { index in
                        let change = entries[index]
                        VStack(alignment: .leading, spacing: 6) {
                            Text(change.type).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                            Text(change.text).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }
}
