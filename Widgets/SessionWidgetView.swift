import SwiftUI
import WidgetKit

struct SessionWidgetView: View {
    let value: WidgetSnapshot
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var rendering

    private var accent: Color {
        guard rendering == .fullColor else { return .primary }
        return scheme == .dark ? Color(red: 1, green: 0.675, blue: 0.33) : Color(red: 0.718, green: 0.263, blue: 0.07)
    }

    private var status: (String, String) {
        switch value.phase {
        case .idle: ("flame.fill", value.text("Ready", "대기", "待機"))
        case .preparing: ("hourglass", value.text("Preparing", "준비 중", "準備中"))
        case .playing: ("waveform", value.text("Remaining", "남은 시간", "残り時間"))
        case .paused: ("pause.fill", value.text("Paused", "일시정지", "一時停止"))
        case .scheduled: ("clock", value.text("Starts in", "시작까지", "開始まで"))
        case .resting: ("moon.fill", value.text("Next session", "다음 회차", "次のセッション"))
        case .completed: ("checkmark.circle.fill", value.text("Completed", "완료", "完了"))
        case .failed: ("exclamationmark.triangle", value.text("Playback failed", "재생 오류", "再生エラー"))
        case .stale: ("arrow.clockwise", value.text("Check Cinder", "앱에서 확인", "アプリで確認"))
        }
    }

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Label("Cinder", systemImage: status.0).font(.headline).foregroundStyle(accent).widgetAccentable()
                Spacer(minLength: 0)
                if let end = value.deadline {
                    Text(timerInterval: value.date...max(value.date, end), countsDown: true)
                        .font(.system(size: 26, weight: .semibold, design: .rounded)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.56)
                } else if value.phase == .paused {
                    Text(verbatim: Self.duration(value.duration - value.elapsed))
                        .font(.system(size: 26, weight: .semibold, design: .rounded)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.56)
                }
                Text(status.1).font(.subheadline.weight(.medium)).lineLimit(2)
                Spacer(minLength: 0)
                if value.phase == .playing || value.phase == .paused {
                    Group {
                        if let end = value.deadline {
                            ProgressView(timerInterval: value.date.addingTimeInterval(-value.elapsed)...end, countsDown: false)
                        } else {
                            ProgressView(value: value.elapsed, total: max(1, value.duration))
                        }
                    }.labelsHidden().tint(accent).widgetAccentable()
                } else {
                    Text(value.text("Burn-in", "오디오 번인", "エージング")).font(.caption).foregroundStyle(.secondary)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if family == .systemMedium {
                Divider()
                VStack(alignment: .leading, spacing: 5) {
                    if let name = value.earphone { Label(name, systemImage: "headphones").privacySensitive() }
                    if let output = value.output { Label(output, systemImage: "speaker.wave.2").privacySensitive() }
                    if let signal = value.signal { Text(signal).foregroundStyle(.secondary) }
                    if let finish = value.finish ?? value.start {
                        Spacer(minLength: 0)
                        Text(value.finish == nil ? value.text("Starts", "시작 시각", "開始時刻")
                            : value.text("Plan finishes", "계획 종료 예상", "終了予定"))
                            .font(.caption).foregroundStyle(.secondary)
                        Text(finish, format: .dateTime.month().day().hour().minute()).fontWeight(.medium)
                    } else if value.phase == .idle || value.phase == .stale {
                        Text(value.text("Open Cinder", "Cinder 열기", "Cinder を開く")).foregroundStyle(.secondary)
                    }
                }.font(.subheadline).lineLimit(1).minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }.environment(\.locale, Locale(identifier: value.language))
    }

    private static func duration(_ seconds: Double) -> String {
        let s = Int(ceil(max(0, seconds)))
        return String(format: "%02d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }
}
