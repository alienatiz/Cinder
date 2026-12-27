import SwiftUI
import WidgetKit

struct EarphoneWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.profileKind, provider: CinderProvider()) { entry in
            EarphoneWidgetView(value: entry.value)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Earphone progress")
        .description("Compare signal time with each pair’s burn-in goal.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct EarphoneWidgetView: View {
    let value: WidgetSnapshot
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var rendering
    private var accent: Color { rendering.cinderAccent(scheme) }
    private var capacity: Int { family == .systemLarge ? 5 : 2 }

    var body: some View {
        let profiles = value.profiles ?? []
        VStack(alignment: .leading, spacing: 6) {
            if let first = profiles.first, family == .systemSmall {
                HStack {
                    ring(first, size: 44)
                    Spacer()
                    Text(first.progress, format: .percent.precision(.fractionLength(0)).rounded(rule: .down))
                        .font(.headline.monospacedDigit()).foregroundStyle(accent).widgetAccentable()
                }
                Spacer(minLength: 0)
                Text(first.name).font(.headline).privacySensitive()
                times(first).font(.subheadline)
            } else {
                HStack {
                    Label(value.text("Earphones", "이어폰", "イヤホン"), systemImage: "headphones")
                        .font(.headline).foregroundStyle(accent).widgetAccentable()
                    Spacer(minLength: 0)
                    if profiles.count > capacity {
                        Text("+\(profiles.count - capacity)").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if profiles.isEmpty {
                    Spacer(minLength: 0)
                    Text(value.text("Add a profile in Cinder", "Cinder에서 프로필 추가", "Cinder でプロファイルを追加"))
                        .font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
                    Spacer(minLength: 0)
                } else {
                    ForEach(profiles.prefix(capacity)) { profile in
                        HStack(spacing: 10) {
                            ring(profile, size: 34)
                            Text(profile.name).font(.subheadline.weight(.medium)).privacySensitive()
                            Spacer(minLength: 0)
                            times(profile).font(.subheadline).layoutPriority(1)
                        }
                        .frame(maxHeight: 49)
                        .accessibilityElement(children: .combine)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .lineLimit(1).minimumScaleFactor(0.8)
        .environment(\.locale, Locale(identifier: value.language))
    }

    private func ring(_ profile: WidgetSnapshot.Profile, size: CGFloat) -> some View {
        ZStack {
            Circle().stroke(.secondary.opacity(0.2), lineWidth: 4)
            if profile.progress > 0 {
                Circle().trim(from: 0, to: profile.progress)
                    .stroke(accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90)).widgetAccentable()
            }
            Image(systemName: profile.progress >= 1 ? "checkmark" : "headphones")
                .font(.system(size: size * 0.42, weight: .medium))
        }
        .frame(width: size, height: size).padding(2).accessibilityHidden(true)
    }

    private func times(_ profile: WidgetSnapshot.Profile) -> some View {
        let signal = hours(profile.signalSeconds)
        let goal = hours(profile.targetSeconds)
        return HStack(spacing: 4) {
            Text(signal).fontWeight(.semibold)
            Text("/ " + goal).foregroundStyle(.secondary)
        }
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(value.text("Signal time", "신호 재생 시간", "信号再生時間") + " " + signal
            + ", " + value.text("Goal", "목표", "目標") + " " + goal)
    }

    private func hours(_ seconds: Double) -> String {
        let minutes = Int(min(max(0, seconds), 1e12) / 60)
        return String(format: "%ld:%02ld", minutes / 60, minutes % 60)
    }
}
