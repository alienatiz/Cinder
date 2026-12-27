import SwiftUI
import WidgetKit

@main struct CinderWidgets: WidgetBundle {
    var body: some Widget {
        SessionWidget()
        EarphoneWidget()
    }
}

struct CinderEntry: TimelineEntry {
    let date: Date
    let value: WidgetSnapshot
}

struct CinderProvider: TimelineProvider {
    func placeholder(in context: Context) -> CinderEntry {
        let now = Date()
        let sample = WidgetSnapshot(date: now, phase: .playing, language: Locale.current.language.languageCode?.identifier ?? "en",
                                    duration: 14400, elapsed: 9000, finish: now.addingTimeInterval(5400),
                                    earphone: "Studio IEM", output: "USB DAC", signal: "Pink Noise", profiles: [
                                        .init(id: UUID(), name: "Studio IEM", signalSeconds: 91500, targetSeconds: 144000),
                                        .init(id: UUID(), name: "Over-ear", signalSeconds: 32100, targetSeconds: 72000)
                                    ])
        return CinderEntry(date: now, value: sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (CinderEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : current())
    }

    private func current() -> CinderEntry {
        let now = Date()
        let value = WidgetSnapshot.load(from: WidgetSnapshot.sharedURL)
            ?? WidgetSnapshot(date: now, phase: .idle, language: Locale.current.language.languageCode?.identifier ?? "en")
        return CinderEntry(date: now, value: value.visible(at: now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CinderEntry>) -> Void) {
        let entry = current()
        var entries = [entry]
        if let end = entry.value.expires, end > entry.date {
            entries.append(CinderEntry(date: end, value: entry.value.visible(at: end)))
        }
        let refresh = entry.date.addingTimeInterval(30 * 60)
        completion(Timeline(entries: entries, policy: .after(min(refresh, entry.value.expires ?? refresh))))
    }
}

extension WidgetSnapshot {
    func text(_ en: String, _ ko: String, _ ja: String) -> String {
        switch language { case "ko": ko; case "ja": ja; default: en }
    }
}

struct SessionWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.sessionKind, provider: CinderProvider()) { entry in
            SessionWidgetView(value: entry.value)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Burn-in session")
        .description("Check the remaining time, output and estimated finish.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

extension WidgetRenderingMode {
    func cinderAccent(_ scheme: ColorScheme) -> Color {
        guard self == .fullColor else { return .primary }
        return scheme == .dark ? Color(red: 1, green: 0.675, blue: 0.33) : Color(red: 0.718, green: 0.263, blue: 0.07)
    }
}
