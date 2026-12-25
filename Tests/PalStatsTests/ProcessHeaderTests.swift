import SwiftUI
import XCTest
@testable import PalStats

final class ProcessHeaderTests: XCTestCase {
    @MainActor
    func testSortLabelWidth() {
        _ = NSApplication.shared
        let model = ProcessListModel()
        func widths() -> [CGFloat] {
            [("进程名称", ProcessListProvider.SortOrder.name), ("CPU", .cpu), ("内存", .memory)].map { title, column in
                NSHostingView(rootView: ProcessSortLabel(title: title, active: model.sortOrder == column,
                                                       ascending: model.ascending)).fittingSize.width
            }
        }
        let original = widths()
        for column in [ProcessListProvider.SortOrder.memory, .memory, .name, .cpu] {
            model.sort(by: column)
            XCTAssertEqual(widths(), original)
        }
    }
}
