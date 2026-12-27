// Only compile and link this fixture. It is outside the application and widget targets.
import SwiftUI
import WidgetKit

private struct Entry: TimelineEntry { let date: Date }
private struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(placeholder(in: context))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [placeholder(in: context)], policy: .never))
    }
}

@main struct WidgetSDKProbe: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CinderSDKProbe", provider: Provider()) { entry in
            Text(timerInterval: entry.date...entry.date.addingTimeInterval(60), countsDown: true)
                .containerBackground(.background, for: .widget)
        }
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
