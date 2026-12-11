import XCTest
@testable import GalaxyControlCore

final class SharedStoreTests: XCTestCase {
    func testWidgetSnapshotRoundTrip() throws {
        let container = try XCTUnwrap(SharedStore.containerURL)
        XCTAssertTrue(
            container.path.contains("com.galaxycontrol.app.widgets"),
            "Local builds must share through the widget container: \(container.path)"
        )

        let snapshot = WidgetSnapshot(
            deviceName: "Test Phone",
            isConnected: true,
            batteryLevel: 72
        )
        try SharedStore.saveWidgetSnapshot(snapshot)

        let loaded = try XCTUnwrap(SharedStore.loadWidgetSnapshot())
        XCTAssertEqual(loaded.deviceName, "Test Phone")
        XCTAssertEqual(loaded.batteryLevel, 72)
        XCTAssertTrue(loaded.isConnected)

        if let url = SharedStore.snapshotURL {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
