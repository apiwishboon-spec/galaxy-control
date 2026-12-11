import XCTest
@testable import GalaxyControlCore

final class CoreServiceTests: XCTestCase {
    func testProcessRunnerCapturesOutput() async throws {
        let runner = ProcessRunner()
        let result = try await runner.run(
            executable: "/bin/sh",
            arguments: ["-c", "echo hello; echo oops >&2"]
        )
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertEqual(result.stdoutString.trimmingCharacters(in: .whitespacesAndNewlines), "hello")
        XCTAssertEqual(result.stderrString.trimmingCharacters(in: .whitespacesAndNewlines), "oops")
    }

    func testProcessRunnerTimeout() async {
        let runner = ProcessRunner()
        do {
            _ = try await runner.run(
                executable: "/bin/sleep",
                arguments: ["2"],
                timeout: 0.2
            )
            XCTFail("Expected timeout")
        } catch {
            XCTAssertTrue(error is ProcessRunnerError)
        }
    }

    func testProcessRunnerStreaming() async throws {
        let runner = ProcessRunner()
        let collector = LineCollector()
        let result = try await runner.runStreaming(
            executable: "/bin/sh",
            arguments: ["-c", "printf 'one\\ntwo\\n'; printf 'err\\n' >&2"],
            onStdoutLine: { line in collector.append("out:\(line)") },
            onStderrLine: { line in collector.append("err:\(line)") }
        )
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertTrue(collector.lines.contains("out:one"))
        XCTAssertTrue(collector.lines.contains("out:two"))
        XCTAssertTrue(collector.lines.contains("err:err"))
    }

    func testHistoryStoreRoundTrip() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GalaxyControlTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = try HistoryStore(url: directory.appendingPathComponent("history.sqlite"))
        let now = Date()

        try await store.insertTelemetry(
            TelemetryPoint(
                timestamp: now,
                batteryLevel: 78,
                isCharging: true,
                cpuPercent: 12.5,
                memoryUsedBytes: 4_000,
                memoryTotalBytes: 8_000,
                storageUsedBytes: 50_000,
                storageTotalBytes: 100_000
            ),
            serial: "R5CX"
        )

        let event = ActivityEvent(
            timestamp: now,
            deviceSerial: "R5CX",
            kind: .connection,
            title: "Connected",
            message: "USB",
            success: true
        )
        try await store.insertEvent(event)

        let record = TransferRecord(
            timestamp: now,
            deviceSerial: "R5CX",
            direction: .download,
            localPath: "/tmp/file",
            remotePath: "/sdcard/file",
            byteCount: 123,
            success: true
        )
        try await store.insertTransfer(record)

        let points = try await store.telemetry(serial: "R5CX")
        XCTAssertEqual(points.count, 1)
        XCTAssertEqual(points[0].batteryLevel, 78)
        XCTAssertEqual(points[0].isCharging, true)
        XCTAssertEqual(points[0].cpuPercent, 12.5)

        let events = try await store.events()
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events[0].title, "Connected")

        let transfers = try await store.transfers()
        XCTAssertEqual(transfers.count, 1)
        XCTAssertEqual(transfers[0].byteCount, 123)

        try await store.prune(olderThanDays: 7)
        let afterPrune = try await store.events()
        XCTAssertEqual(afterPrune.count, 1)

        try await store.clearHistory()
        let clearedEvents = try await store.events()
        XCTAssertTrue(clearedEvents.isEmpty)
    }

    func testWidgetSnapshotCodable() throws {
        let original = WidgetSnapshot(
            deviceName: "Galaxy A36",
            model: "SM-A366B",
            androidVersion: "15",
            connectionLabel: "Wi-Fi",
            isConnected: true,
            batteryLevel: 80,
            isCharging: false,
            cpuPercent: 10,
            memoryUsedBytes: 4,
            memoryTotalBytes: 8,
            storageUsedBytes: 50,
            storageTotalBytes: 100,
            lastConnection: Date(timeIntervalSince1970: 1_700_000_000),
            updatedAt: Date(timeIntervalSince1970: 1_700_000_100)
        )
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(WidgetSnapshot.self, from: data)
        XCTAssertEqual(decoded, original)
    }

    func testMdnsServiceMatching() {
        let trusted = TrustedDevice(
            displayName: "Galaxy A36",
            hardwareSerial: "R5CX1234567",
            lastSerial: "adb-R5CX1234567-abc._adb-tls-connect._tcp",
            isWireless: true
        )
        let service = MDNSService(
            name: "adb-R5CX1234567-xyz",
            type: "_adb-tls-connect._tcp",
            host: "192.168.1.5",
            port: 41234
        )
        XCTAssertTrue(service.isConnectService)
        XCTAssertTrue(trusted.lastSerial.contains("R5CX1234567"))
    }
}

private final class LineCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String] = []

    var lines: [String] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func append(_ line: String) {
        lock.lock()
        storage.append(line)
        lock.unlock()
    }
}
