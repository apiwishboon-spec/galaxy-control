import XCTest
@testable import GalaxyControlCore

final class ParserTests: XCTestCase {
    func testAdbDevicesParsing() {
        let output = """
        List of devices attached
        R5CX1234567            device usb:1-1 product:a36xxx model:SM_A366B device:a36xxx transport_id:1
        adb-R5CX1234567-abcde._adb-tls-connect._tcp device product:a36xxx model:SM_A366B device:a36xxx transport_id:2
        192.168.1.9:5555       offline transport_id:3
        emulator-5554          device product:sdk_gphone64 model:sdk_gphone64 device:emu64 transport_id:4
        """

        let devices = AdbDevicesParser.parse(output)
        XCTAssertEqual(devices.count, 4)

        let usb = devices.first { $0.connection == .usb }
        XCTAssertNotNil(usb)
        XCTAssertEqual(usb?.serial, "R5CX1234567")
        XCTAssertEqual(usb?.modelName, "SM A366B")
        XCTAssertTrue(usb?.state.isUsable == true)

        let wireless = devices.first { $0.connection == .wireless && $0.state == .device }
        XCTAssertNotNil(wireless)
        XCTAssertEqual(wireless?.model, "SM_A366B")

        let offline = devices.first { $0.serial == "192.168.1.9:5555" }
        XCTAssertEqual(offline?.state, .offline)
        XCTAssertEqual(offline?.wirelessEndpoint, "192.168.1.9:5555")

        let emulator = devices.first { $0.serial == "emulator-5554" }
        XCTAssertEqual(emulator?.connection, .emulator)
    }

    func testAdbUnauthorizedState() {
        let output = """
        List of devices attached
        R5CX1234567 unauthorized usb:1-1 transport_id:1
        """
        let devices = AdbDevicesParser.parse(output)
        XCTAssertEqual(devices.first?.state, .unauthorized)
    }

    func testGetPropParsing() {
        let output = """
        [ro.product.manufacturer]: [samsung]
        [ro.product.model]: [SM-A366B]
        [ro.build.version.sdk]: [35]
        [ro.build.version.release]: [15]
        [persist.sys.timezone]: [Europe/Amsterdam]
        [some.value]: [contains ] brackets]
        """
        let props = GetPropParser.parse(output)
        XCTAssertEqual(props["ro.product.manufacturer"], "samsung")
        XCTAssertEqual(props["ro.product.model"], "SM-A366B")
        XCTAssertEqual(props["ro.build.version.sdk"], "35")
        XCTAssertEqual(props["some.value"], "contains ] brackets")

        let details = DeviceDetailsParser.parse(props: props)
        XCTAssertEqual(details.manufacturer, "samsung")
        XCTAssertEqual(details.model, "SM-A366B")
        XCTAssertEqual(details.sdkInt, 35)
        XCTAssertEqual(details.androidVersionText, "Android 15 (API 35)")
    }

    func testDisplayParsing() {
        let info = DisplayInfoParser.parse(
            sizeOutput: "Physical size: 1080x2340\nOverride size: 720x1560",
            densityOutput: "Physical density: 450\nOverride density: 420"
        )
        XCTAssertEqual(info.width, 1080)
        XCTAssertEqual(info.height, 2340)
        XCTAssertEqual(info.densityDPI, 450)
        XCTAssertEqual(info.effectiveWidth, 720)
        XCTAssertEqual(info.effectiveHeight, 1560)
        XCTAssertEqual(info.effectiveDensityDPI, 420)
        XCTAssertEqual(info.resolutionText, "720 × 1560")
    }

    func testBatteryParsing() {
        let output = """
        Current Battery Service state:
          AC powered: false
          USB powered: true
          Wireless powered: false
          Dock powered: false
          Max charging current: 500000
          Max charging voltage: 5000000
          status: 2
          health: 2
          present: true
          level: 85
          scale: 100
          voltage: 4300
          temperature: 310
          technology: Li-ion
          current now: -450000
          Charge counter: 4942000
        """
        let battery = BatteryParser.parse(output)
        XCTAssertNotNil(battery)
        XCTAssertEqual(battery?.percentage, 85)
        XCTAssertEqual(battery?.status, .charging)
        XCTAssertEqual(battery?.powerSource, .usb)
        XCTAssertEqual(battery?.temperatureCelsius ?? 0, 31, accuracy: 0.01)
        XCTAssertEqual(battery?.voltageVolts ?? 0, 4.3, accuracy: 0.001)
        XCTAssertEqual(battery?.currentAmps ?? 0, -0.45, accuracy: 0.001)
        XCTAssertEqual(battery?.chargeCounterMilliampHours ?? 0, 4942, accuracy: 0.1)
    }

    func testMemoryParsing() {
        let output = """
        MemTotal:        8000000 kB
        MemFree:         1000000 kB
        MemAvailable:    4000000 kB
        Buffers:          100000 kB
        Cached:          2000000 kB
        SwapTotal:       1000000 kB
        SwapFree:         500000 kB
        """
        let reading = MemInfoParser.parse(output)
        XCTAssertNotNil(reading)
        XCTAssertEqual(reading?.memory.totalBytes, 8_000_000 * 1024)
        XCTAssertEqual(reading?.memory.availableBytes, 4_000_000 * 1024)
        XCTAssertEqual(reading?.memory.usedBytes, 4_000_000 * 1024)
        XCTAssertEqual(reading?.memory.swapTotalBytes, 1_000_000 * 1024)
    }

    func testCpuParsing() {
        let standard = """
        Load: 4.3 / 3.9 / 3.5
        CPU usage: 12.5% user + 7.5% kernel + 0.5% iowait + 0.5% irq
        """
        let reading = CpuUsageParser.parse(standard)
        XCTAssertEqual(reading.percent ?? 0, 21.0, accuracy: 0.001)
        XCTAssertEqual(reading.loadAverage, [4.3, 3.9, 3.5])

        let alternate = """
        Load: 1.0 / 1.0 / 1.0
        12% TOTAL: 8% user + 3% kernel + 1% iowait
        """
        XCTAssertEqual(CpuUsageParser.parse(alternate).percent ?? 0, 12.0, accuracy: 0.001)
    }

    func testUptimeParsing() {
        XCTAssertEqual(UptimeParser.parse("12345.67 45678.90\n") ?? 0, 12345.67, accuracy: 0.001)
        XCTAssertNil(UptimeParser.parse(""))
    }

    func testStorageParsing() {
        let output = """
        Filesystem     1K-blocks     Used Available Use% Mounted on
        /dev/block/dm-42 116000000 50000000 66000000 44% /data
        /dev/fuse       116000000 50000000 66000000 44% /storage/emulated
        """
        let snapshot = DfParser.parse(output)
        XCTAssertEqual(snapshot.volumes.count, 2)
        XCTAssertEqual(snapshot.primaryVolume?.mountPath, "/storage/emulated")
        XCTAssertEqual(snapshot.volumes.first?.totalBytes, 116_000_000 * 1024)
        XCTAssertEqual(snapshot.volumes.first?.usedFraction ?? 0, 50.0 / 116.0, accuracy: 0.0001)
    }

    func testDirectoryListingParsing() {
        let output = """
        total 48
        drwxrwx--x 2 root sdcard_rw 4096 2025-01-02 10:30 DCIM
        -rw-rw---- 1 u0_a1 sdcard_rw 12345 2025-01-02 10:31 My Photo.jpg
        lrwxrwxrwx 1 root root 21 2024-12-31 09:00 sdcard -> /storage/self/primary
        -rw-rw---- 1 u0_a1 sdcard_rw 999 May 4 08:15 old file.txt
        """
        let entries = LsParser.parse(output, parentPath: "/sdcard")
        XCTAssertEqual(entries.count, 4)
        let dcim = entries.first { $0.name == "DCIM" }
        XCTAssertTrue(dcim?.isDirectory == true)
        let photo = entries.first { $0.name == "My Photo.jpg" }
        XCTAssertEqual(photo?.sizeBytes, 12345)
        let link = entries.first { $0.name == "sdcard" }
        XCTAssertTrue(link?.isSymlink == true)
        let oldFile = entries.first { $0.name == "old file.txt" }
        XCTAssertNotNil(oldFile)
        XCTAssertNotNil(oldFile?.modifiedAt)
    }

    func testTopParsing() {
        let output = """
        Tasks: 10 total,   1 running
          PID USER         PR  NI VIRT  RES  SHR S[%CPU] %MEM     TIME+ ARGS
         1234 u0_a123     20   0 4.5G 300M 100M S  12.0   5.2   1:00.00 com.example.app
          999 root        20   0 1.0G 100M  50M S   2.5   1.0   0:10.00 system_server
        """
        let processes = TopParser.parse(output)
        XCTAssertEqual(processes.count, 2)
        XCTAssertEqual(processes[0].pid, 1234)
        XCTAssertEqual(processes[0].name, "com.example.app")
        XCTAssertEqual(processes[0].cpuPercent, 12.0)
        XCTAssertEqual(processes[1].memoryPercent, 1.0)
    }

    func testPsParsing() {
        let output = """
        PID USER NAME
        123 u0_a1 com.example
        456 root system_server
        """
        let processes = PsParser.parse(output)
        XCTAssertEqual(processes.count, 2)
        XCTAssertEqual(processes[0].name, "com.example")
    }

    func testMdnsParsing() {
        let output = """
        List of discovered mdns services
        adb-R5CX123-abc	_adb-tls-pairing._tcp	192.168.1.5:37419
        adb-R5CX123-def	_adb-tls-connect._tcp	192.168.1.5:41123
        """
        let services = MdnsParser.parse(output)
        XCTAssertEqual(services.count, 2)
        XCTAssertEqual(services[0].endpoint, "192.168.1.5:37419")
        XCTAssertTrue(services[0].isPairingService)
        XCTAssertTrue(services[1].isConnectService)
    }

    func testNotificationParsing() {
        let output = """
        Current Notification State:
        Notification List:
          NotificationRecord(0x1: pkg=com.whatsapp user=0 id=42 tag=chat when=1700000000000 flags=0x2)
            android.title=String (Alice)
            android.text=String (Hello there)
            channelId=String (messages)
          NotificationRecord(0x2: pkg=com.android.systemui user=0 id=7)
            android.title=null
        Notification listeners:
          listener 0x3
        """
        let notifications = NotificationParser.parse(output)
        XCTAssertEqual(notifications.count, 2)
        XCTAssertEqual(notifications[0].packageName, "com.whatsapp")
        XCTAssertEqual(notifications[0].title, "Alice")
        XCTAssertEqual(notifications[0].text, "Hello there")
        XCTAssertTrue(notifications[0].isOngoing)
        XCTAssertTrue(notifications[0].contentAvailable)
        XCTAssertFalse(notifications[1].contentAvailable)
    }

    func testShellQuoting() {
        XCTAssertEqual(ShellQuote.quote("/sdcard/My Files"), "'/sdcard/My Files'")
        XCTAssertEqual(ShellQuote.quote("it's"), "'it'\\''s'")
        XCTAssertEqual(ShellQuote.inputTextArgument("hello world"), "'hello%sworld'")
        XCTAssertNil(ShellQuote.inputTextArgument("line\nbreak"))
        XCTAssertNil(ShellQuote.inputTextArgument(String(repeating: "a", count: 2_001)))
    }
}
