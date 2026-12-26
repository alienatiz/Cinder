import SwiftUI
import CinderCore

struct OutputCheckButton: View {
    @ObservedObject var model: AppModel
    @State private var confirming = false

    var body: some View {
        if model.checkingOutput {
            Button(action: model.stop) {
                Label(model.t("Stop"), systemImage: "stop.fill")
            }
        } else if !model.isLocked {
            Button { confirming = true } label: {
                Label(model.t("Output check"), systemImage: "speaker.wave.2")
            }
            .fixedSize().disabled(model.device == nil)
            .popover(isPresented: $confirming) {
                VStack(alignment: .leading, spacing: 12) {
                    Label(model.device?.name ?? model.t("Select output"), systemImage: "speaker.wave.2")
                        .font(.headline).lineLimit(2).truncationMode(.middle)
                    Text(model.t("Pink-like noise") + " · " + GainPolicy.display(GainPolicy.outputCheck(model.settings.gainDB)))
                    Text(model.t("Run with earphones out of your ears. Start with low system/DAC volume."))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(model.t("This check ends automatically and stays out of session history."))
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button(model.t("Cancel")) { confirming = false }.keyboardShortcut(.cancelAction)
                        Spacer()
                        Button {
                            confirming = false
                            model.checkOutput()
                        } label: {
                            Label(model.t("Play for 5 seconds"), systemImage: "play.fill")
                        }.disabled(model.isLocked || model.device == nil)
                    }
                }.padding(18).frame(width: 340)
            }
            .onChange(of: model.selectedUID) { _, _ in confirming = false }
            .onDisappear { confirming = false }
        }
    }
}
