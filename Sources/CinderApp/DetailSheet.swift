import SwiftUI

struct DetailSheet<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let done: String
    let content: Content
    init(title: String, done: String, @ViewBuilder content: () -> Content) {
        self.title = title; self.done = done; self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(title).font(.title2)
                Spacer()
                Button(done) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }.padding(24).frame(width: 1050, height: 640)
    }
}

/// Only the list under the pointer pages horizontally. Other controls stay in place.
struct PagedRows<Content: View>: View {
    @Binding var page: Int
    let count: Int
    @ViewBuilder let content: (Int) -> Content

    var body: some View {
        Group {
            if count > 1 {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 0) {
                        ForEach(0..<count, id: \.self) { index in
                            content(index)
                                .frame(maxHeight: .infinity, alignment: .topLeading)
                                .containerRelativeFrame(.horizontal, alignment: .leading)
                                .id(index)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: Binding<Int?>(
                    get: { min(page, count - 1) },
                    set: { index in
                        guard let index, (0..<count).contains(index), page != index else { return }
                        page = index
                    }
                ), anchor: .center)
            } else {
                content(0).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .onChange(of: count) { _, total in page = min(page, max(0, total - 1)) }
    }
}

struct PageControls: View {
    @ObservedObject var model: AppModel
    @Binding var page: Int
    let count: Int
    var body: some View {
        HStack(spacing: 8) {
            Button { page = max(0, page - 1) } label: {
                Image(systemName: "chevron.left").frame(width: 20, height: 20)
            }.disabled(page == 0).help(model.t("Previous")).accessibilityLabel(model.t("Previous"))
            Text("\(min(page + 1, max(1, count))) / \(max(1, count))").monospacedDigit()
                .frame(minWidth: 72).help(model.t("Swipe between pages"))
            Button { page = min(count - 1, page + 1) } label: {
                Image(systemName: "chevron.right").frame(width: 20, height: 20)
            }.disabled(page + 1 >= count).help(model.t("Next")).accessibilityLabel(model.t("Next"))
        }
        .controlSize(.large)
    }
}
