import XCTest
@testable import PipitCore

final class PluginTests: XCTestCase {
    func testClock() async throws {
        let output = try await Plugin.preview(Widget("Tokyo", "TYO {time:Asia/Tokyo}", ["Tokyo", "{date:Asia/Tokyo}"]))
        XCTAssertTrue(output.title.hasPrefix("TYO "))
        XCTAssertEqual(output.rows.count, 3)
        XCTAssertEqual(output.rows.last, "Refresh")
    }
}
