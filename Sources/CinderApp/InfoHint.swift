import AppKit
import SwiftUI
import CinderCore

// Give the whole icon target a native help tag without intercepting clicks.
struct InfoHelpTag: NSViewRepresentable {
    let text: String

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.setAccessibilityElement(false)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        if view.toolTip != text { view.toolTip = text }
    }
}

@MainActor struct InfoHint: View {
    let summary: String
    let text: String
    var symbol = "info.circle"
    var label: String? = nil
    var tint: Color = .secondary
    @State private var visible = false
    @State private var hovering = false

    var body: some View {
        Button { visible.toggle() } label: {
            Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(Color.primary.opacity(hovering || visible ? 0.09 : 0), in: Circle())
                .padding(4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label ?? summary))
        .accessibilityHint(Text(text))
        .background { InfoHelpTag(text: summary).allowsHitTesting(false) }
        .onHover { hovering = $0 }
        .popover(isPresented: $visible, arrowEdge: .bottom) {
            Text(text).font(.body).lineSpacing(3)
                .frame(width: 310, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                .padding(14)
                .onExitCommand { visible = false }
        }
        .onDisappear { visible = false; hovering = false }
        .padding(-4)
    }
}

struct ActionPicker: View {
    @ObservedObject var model: AppModel
    var body: some View {
        HStack {
            Picker(model.t("Action"), selection: Binding(get: { model.settings.selectedProgram }, set: {
                guard !model.isLocked else { return }
                model.settings.program = $0; model.resetProgressForConfiguration()
            })) {
                ForEach(PlaybackProgram.allCases, id: \.self) { program in Text(model.t(program.label)).tag(program) }
            }.disabled(model.isLocked)
            InfoHint(summary: model.t("Cycle tooltip"), text: model.t("Cycle help"))
        }
    }
}
