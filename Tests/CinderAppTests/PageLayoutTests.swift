import SwiftUI
import XCTest
@testable import CinderApp

final class PageLayoutTests: XCTestCase {
    private final class Pages: ObservableObject {
        @Published var page = 0
        @Published var count = 2
    }

    private struct ListView: View {
        @ObservedObject var pages: Pages

        var body: some View {
            PagedRows(page: $pages.page, count: pages.count) { index in
                Text("Page \(index)").frame(maxWidth: .infinity, maxHeight: .infinity)
            }.frame(width: 270, height: 160)
        }
    }

    @MainActor func testHorizontalScrollUpdatesPageAndShorterListResetsIt() async throws {
        _ = NSApplication.shared
        let pages = Pages()
        let host = NSHostingView(rootView: ListView(pages: pages))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 270, height: 160),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()

        func checkPage(_ expected: Int) async throws {
            for _ in 0..<50 {
                if pages.page == expected { return }
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertEqual(pages.page, expected)
        }

        let wheel = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                          wheel1: 0, wheel2: -270, wheel3: 0))
        wheel.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        let view = try XCTUnwrap(host.hitTest(NSPoint(x: 135, y: 80)))
        view.scrollWheel(with: try XCTUnwrap(NSEvent(cgEvent: wheel)))
        try await checkPage(1)

        pages.count = 1
        host.layoutSubtreeIfNeeded()
        try await checkPage(0)
    }
}
