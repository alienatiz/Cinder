import SwiftUI
import CinderStorage

struct OutputRouteEvent: Codable, Hashable {
    enum Kind: String, Codable {
        case systemChanged, disconnected, unavailable

        var label: String {
            switch self {
            case .systemChanged: return "macOS output changed"
            case .disconnected: return "Cinder output disconnected"
            case .unavailable: return "Cinder output unavailable"
            }
        }
    }

    let date: Date
    let kind: Kind
    let selected: String
    let from: String?
    let to: String?

    init(_ kind: Kind, selected: String, from: String? = nil, to: String? = nil) {
        date = Date()
        self.kind = kind
        self.selected = String(selected.prefix(256))
        self.from = from.map { String($0.prefix(256)) }
        self.to = to.map { String($0.prefix(256)) }
    }
}

extension AppModel {
    private var routeHistoryURL: URL { storage.directory.appendingPathComponent("swift-output-routes-v1.json") }

    func loadRouteHistory() {
        guard FileManager.default.fileExists(atPath: routeHistoryURL.path) else { return }
        do {
            let saved = try Documents.read([OutputRouteEvent].self, at: routeHistoryURL)
            routeEvents = Array(saved.prefix(30))
        } catch { routeHistoryUnavailable = true }
    }

    func saveRouteChange(_ event: OutputRouteEvent?) {
        if let event { routeEvents = [event] + routeEvents.prefix(29) }
        else { routeEvents = [] }
        guard !routeHistoryUnavailable else { return }
        do { try Documents.write(routeEvents, to: routeHistoryURL) }
        catch { routeHistoryUnavailable = true }
    }
}

struct OutputRouteHistory: View {
    @ObservedObject var model: AppModel
    @State private var page = 0
    @State private var confirming = false

    var body: some View {
        let pages = max(1, (model.routeEvents.count + 3) / 4)
        VStack(alignment: .leading, spacing: 12) {
            Text(model.t("Output changes")).font(.headline).accessibilityAddTraits(.isHeader)
            Text(model.t("Pinned output help")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if model.routeHistoryUnavailable {
                Label(model.t("Output history error"), systemImage: "exclamationmark.triangle")
            }
            if model.routeEvents.isEmpty {
                Text(model.t("No output changes")).foregroundStyle(.secondary)
            } else {
                PagedRows(page: $page, count: pages) { index in
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(model.routeEvents.dropFirst(index * 4).prefix(4)), id: \.self) { event in
                            row(event)
                        }
                    }
                }.frame(height: CGFloat(min(model.routeEvents.count, 4)) * 66)
                HStack {
                    if pages > 1 { PageControls(model: model, page: $page, count: pages) }
                    Spacer()
                    Button(model.t("Clear"), role: .destructive) { confirming = true }
                        .disabled(model.routeHistoryUnavailable)
                        .confirmationDialog(model.t("Clear output changes?"), isPresented: $confirming,
                                            titleVisibility: .visible) {
                            Button(model.t("Delete"), role: .destructive) { model.saveRouteChange(nil) }
                            Button(model.t("Cancel"), role: .cancel) {}
                        }
                }
            }
        }
        .padding(18).frame(width: 440)
    }

    private func row(_ event: OutputRouteEvent) -> some View {
        let unknown = model.t("Not reported")
        let path = (event.from ?? unknown) + " → " + (event.to ?? unknown)
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(model.t(event.kind.label)).fontWeight(.medium)
                Spacer()
                Text(event.date, format: .dateTime.month().day().hour().minute().second())
                    .environment(\.locale, Locale(identifier: model.language))
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            if event.kind == .systemChanged { Text(path).help(path) }
            Label(event.selected, systemImage: "pin.fill").foregroundStyle(.secondary).help(event.selected)
        }.lineLimit(1).truncationMode(.middle).accessibilityElement(children: .combine)
    }
}
