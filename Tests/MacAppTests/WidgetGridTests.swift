import SwiftUI
import Testing
import TurgaiDesign

/// The grid places each widget at the size the widget takes, whatever wraps the widgets.
@MainActor
@Suite struct WidgetGridTests {
    private struct Page: Identifiable, Hashable {
        let id: Int
        let size: WidgetSize
    }

    /// How tall `grid` is, drawn 288 points wide.
    private func height(of grid: some View) -> CGFloat? {
        let renderer = ImageRenderer(content: grid.frame(width: 288))
        return renderer.cgImage.map { CGFloat($0.height) / renderer.scale }
    }

    /// Pages the person can drag into order: two smalls share a row, 138 tall, and a medium takes
    /// the next, 12 under it: 288. SwiftUI's reordering wraps each, and only what a widget takes
    /// reaches the grid through it.
    @Test func widgetsThatCanBeReorderedKeepTheirSizes() {
        let pages = [Page(id: 1, size: .small), Page(id: 2, size: .small), Page(id: 3, size: .medium)]
        let grid = WidgetGrid {
            ForEach(pages) { page in
                Widget("Page", size: page.size, tone: .surface) { EmptyView() }
            }
            .reorderable()
        }
        .reorderContainer(for: Page.self) { _ in }
        #expect(height(of: grid) == 288)
    }
}
