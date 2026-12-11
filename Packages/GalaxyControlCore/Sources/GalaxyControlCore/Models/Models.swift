import Foundation

// MARK: - Device identity

public enum DeviceConnection: String, Codable, Sendable, CaseIterable {
    case usb
    case wireless
    case emulator
    case unknown

    public var label: String {
        switch self {
        case .usb: "USB"
        case .wireless: "Wi-Fi"
        case .emulator: "Emulator"
        case .unknown: "Unknown"
        }
    }

    public var symbolName: String {
        switch self {
        case .usb: "cable.connector"
        case .wireless: "wifi"
        case .emulator: "desktopcomputer"
        case .unknown: "questionmark.circle"
        }
    }
}

public enum DeviceState: String, Codable, Sendable {
    case device
    case offline
    case unauthorized
    case authorizing
    case connecting
    case recovery
    case sideload
    case bootloader
    case unknown

    public init(rawADBState: String) {
        switch rawADBState {
        case "device": self = .device
        case "offline": self = .offline
        case "unauthorized": self = .unauthorized
        case "authorizing": self = .authorizing
        case "connecting": self = .connecting
        case "recovery": self = .recovery
        case "sideload": self = .sideload
        case "bootloader": self = .bootloader
        default: self = .unknown
        }
    }

    public var isUsable: Bool { self == .device }

    public var label: String {
        switch self {
        case .device: "Connected"
        case .offline: "Offline"
        case .unauthorized: "Authorization required"
        case .authorizing: "Authorizing"
        case .connecting: "Connecting"
        case .recovery: "Recovery"
        case .sideload: "Sideload"
        case .bootloader: "Bootloader"
        case .unknown: "Unknown"
        }
    }
}

public struct DeviceSummary: Identifiable, Hashable, Codable, Sendable {
    public var serial: String
    public var state: DeviceState
    public var stateDetail: String?
    public var model: String?
    public var product: String?
    public var device: String?
    public var transportID: String?
    public var connection: DeviceConnection

    public var id: String { serial }

    public init(
        serial: String,
        state: DeviceState,
        stateDetail: String? = nil,
        model: String? = nil,
        product: String? = nil,
        device: String? = nil,
        transportID: String? = nil,
        connection: DeviceConnection = .unknown
    ) {
        self.serial = serial
        self.state = state
        self.stateDetail = stateDetail
        self.model = model
        self.product = product
        self.device = device
        self.transportID = transportID
        self.connection = connection
    }

    /// The short model advertised by adb, e.g. `SM-A366B` or `Pixel 8`.
    public var modelName: String? {
        guard let model, !model.isEmpty else { return nil }
        return model.replacingOccurrences(of: "_", with: " ")
    }

    public var displayName: String {
        modelName ?? (connection == .wireless ? serial : "Android device")
    }

    /// Wireless debugging endpoints look like
    /// `adb-R5CX...-abcde._adb-tls-connect._tcp` or `192.168.1.42:37123`.
    public var wirelessEndpoint: String? {
        if serial.contains("._adb-tls-connect._tcp") { return nil }
        if serial.contains(":"), !serial.hasPrefix("emulator-") { return serial }
        return nil
    }
}

public struct DisplayInfo: Hashable, Codable, Sendable {
    public var width: Int?
    public var height: Int?
    public var densityDPI: Int?
    public var overrideWidth: Int?
    public var overrideHeight: Int?
    public var overrideDensityDPI: Int?

    public init(
        width: Int? = nil,
        height: Int? = nil,
        densityDPI: Int? = nil,
        overrideWidth: Int? = nil,
        overrideHeight: Int? = nil,
        overrideDensityDPI: Int? = nil
    ) {
        self.width = width
        self.height = height
        self.densityDPI = densityDPI
        self.overrideWidth = overrideWidth
        self.overrideHeight = overrideHeight
        self.overrideDensityDPI = overrideDensityDPI
    }

    public var effectiveWidth: Int? { overrideWidth ?? width }
    public var effectiveHeight: Int? { overrideHeight ?? height }
    public var effectiveDensityDPI: Int? { overrideDensityDPI ?? densityDPI }

    public var resolutionText: String? {
        guard let width = effectiveWidth, let height = effectiveHeight else { return nil }
        return "\(width) × \(height)"
    }
}

public struct DeviceDetails: Hashable, Codable, Sendable {
    public var manufacturer: String?
    public var brand: String?
    public var model: String?
    public var device: String?
    public var product: String?
    public var hardware: String?
    public var board: String?
    public var serialNumber: String?
    public var androidVersion: String?
    public var sdkInt: Int?
    public var buildID: String?
    public var buildFingerprint: String?
    public var securityPatch: String?
    public var abi: String?
    public var supportedABIs: String?
    public var display: DisplayInfo?
    public var buildType: String?
    public var buildTags: String?
    public var isDebuggable: Bool?
    public var baseband: String?
    public var capturedAt: Date

    public init(
        manufacturer: String? = nil,
        brand: String? = nil,
        model: String? = nil,
        device: String? = nil,
        product: String? = nil,
        hardware: String? = nil,
        board: String? = nil,
        serialNumber: String? = nil,
        androidVersion: String? = nil,
        sdkInt: Int? = nil,
        buildID: String? = nil,
        buildFingerprint: String? = nil,
        securityPatch: String? = nil,
        abi: String? = nil,
        supportedABIs: String? = nil,
        display: DisplayInfo? = nil,
        buildType: String? = nil,
        buildTags: String? = nil,
        isDebuggable: Bool? = nil,
        baseband: String? = nil,
        capturedAt: Date = Date()
    ) {
        self.manufacturer = manufacturer
        self.brand = brand
        self.model = model
        self.device = device
        self.product = product
        self.hardware = hardware
        self.board = board
        self.serialNumber = serialNumber
        self.androidVersion = androidVersion
        self.sdkInt = sdkInt
        self.buildID = buildID
        self.buildFingerprint = buildFingerprint
        self.securityPatch = securityPatch
        self.abi = abi
        self.supportedABIs = supportedABIs
        self.display = display
        self.buildType = buildType
        self.buildTags = buildTags
        self.isDebuggable = isDebuggable
        self.baseband = baseband
        self.capturedAt = capturedAt
    }

    public var androidVersionText: String? {
        guard let androidVersion else { return nil }
        if let sdkInt { return "Android \(androidVersion) (API \(sdkInt))" }
        return "Android \(androidVersion)"
    }
}

// MARK: - Battery

public enum BatteryStatus: String, Codable, Sendable {
    case unknown
    case charging
    case discharging
    case notCharging
    case full

    public init(code: Int) {
        switch code {
        case 2: self = .charging
        case 3: self = .discharging
        case 4: self = .notCharging
        case 5: self = .full
        default: self = .unknown
        }
    }

    public var label: String {
        switch self {
        case .unknown: "Unknown"
        case .charging: "Charging"
        case .discharging: "On battery"
        case .notCharging: "Not charging"
        case .full: "Full"
        }
    }

    public var isCharging: Bool { self == .charging || self == .full }

    public var symbolName: String {
        switch self {
        case .charging: "bolt.fill"
        case .discharging: "battery.75percent"
        case .notCharging: "powerplug"
        case .full: "battery.100percent"
        case .unknown: "questionmark.circle"
        }
    }
}

public enum PowerSource: String, Codable, Sendable {
    case none
    case ac
    case usb
    case wireless
    case dock
    case unknown

    public var label: String {
        switch self {
        case .none: "Battery"
        case .ac: "Power adapter"
        case .usb: "USB"
        case .wireless: "Wireless"
        case .dock: "Dock"
        case .unknown: "Unknown"
        }
    }

    public var symbolName: String {
        switch self {
        case .none: "battery.75percent"
        case .ac: "powerplug.fill"
        case .usb: "cable.connector"
        case .wireless: "bolt.horizontal.circle"
        case .dock: "dock.rectangle"
        case .unknown: "questionmark.circle"
        }
    }
}

public struct BatterySnapshot: Hashable, Codable, Sendable {
    public var level: Int
    public var scale: Int
    public var status: BatteryStatus
    public var powerSource: PowerSource
    public var temperatureCelsius: Double?
    public var voltageVolts: Double?
    public var currentAmps: Double?
    public var technology: String?
    public var chargeCounterMilliampHours: Double?
    public var capturedAt: Date

    public init(
        level: Int,
        scale: Int = 100,
        status: BatteryStatus = .unknown,
        powerSource: PowerSource = .none,
        temperatureCelsius: Double? = nil,
        voltageVolts: Double? = nil,
        currentAmps: Double? = nil,
        technology: String? = nil,
        chargeCounterMilliampHours: Double? = nil,
        capturedAt: Date = Date()
    ) {
        self.level = level
        self.scale = scale
        self.status = status
        self.powerSource = powerSource
        self.temperatureCelsius = temperatureCelsius
        self.voltageVolts = voltageVolts
        self.currentAmps = currentAmps
        self.technology = technology
        self.chargeCounterMilliampHours = chargeCounterMilliampHours
        self.capturedAt = capturedAt
    }

    public var percentage: Int {
        guard scale > 0 else { return level }
        return max(0, min(100, Int((Double(level) / Double(scale) * 100).rounded())))
    }

    public var isCharging: Bool { status.isCharging }
}

// MARK: - Performance

public struct MemorySnapshot: Hashable, Codable, Sendable {
    public var totalBytes: Int64
    public var availableBytes: Int64
    public var usedBytes: Int64
    public var freeBytes: Int64?
    public var cachedBytes: Int64?
    public var swapTotalBytes: Int64?
    public var swapFreeBytes: Int64?

    public init(
        totalBytes: Int64,
        availableBytes: Int64,
        usedBytes: Int64,
        freeBytes: Int64? = nil,
        cachedBytes: Int64? = nil,
        swapTotalBytes: Int64? = nil,
        swapFreeBytes: Int64? = nil
    ) {
        self.totalBytes = totalBytes
        self.availableBytes = availableBytes
        self.usedBytes = usedBytes
        self.freeBytes = freeBytes
        self.cachedBytes = cachedBytes
        self.swapTotalBytes = swapTotalBytes
        self.swapFreeBytes = swapFreeBytes
    }

    public var usageFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1, max(0, Double(usedBytes) / Double(totalBytes)))
    }
}

public struct PerformanceSnapshot: Hashable, Codable, Sendable {
    public var cpuPercent: Double?
    public var loadAverage: [Double]
    public var memory: MemorySnapshot
    public var uptimeSeconds: Double
    public var capturedAt: Date

    public init(
        cpuPercent: Double?,
        loadAverage: [Double] = [],
        memory: MemorySnapshot,
        uptimeSeconds: Double,
        capturedAt: Date = Date()
    ) {
        self.cpuPercent = cpuPercent
        self.loadAverage = loadAverage
        self.memory = memory
        self.uptimeSeconds = uptimeSeconds
        self.capturedAt = capturedAt
    }
}

public struct RemoteProcess: Identifiable, Hashable, Codable, Sendable {
    public var pid: Int
    public var user: String
    public var name: String
    public var cpuPercent: Double?
    public var memoryPercent: Double?

    public var id: Int { pid }

    public init(
        pid: Int,
        user: String,
        name: String,
        cpuPercent: Double? = nil,
        memoryPercent: Double? = nil
    ) {
        self.pid = pid
        self.user = user
        self.name = name
        self.cpuPercent = cpuPercent
        self.memoryPercent = memoryPercent
    }
}

// MARK: - Storage

public struct StorageVolume: Identifiable, Hashable, Codable, Sendable {
    public var mountPath: String
    public var filesystem: String
    public var totalBytes: Int64
    public var usedBytes: Int64
    public var availableBytes: Int64

    public var id: String { mountPath }

    public init(
        mountPath: String,
        filesystem: String,
        totalBytes: Int64,
        usedBytes: Int64,
        availableBytes: Int64
    ) {
        self.mountPath = mountPath
        self.filesystem = filesystem
        self.totalBytes = totalBytes
        self.usedBytes = usedBytes
        self.availableBytes = availableBytes
    }

    public var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1, max(0, Double(usedBytes) / Double(totalBytes)))
    }
}

public struct StorageSnapshot: Hashable, Codable, Sendable {
    public var volumes: [StorageVolume]
    public var capturedAt: Date

    public init(volumes: [StorageVolume], capturedAt: Date = Date()) {
        self.volumes = volumes
        self.capturedAt = capturedAt
    }

    /// The user-accessible shared storage volume, falling back to /data.
    public var primaryVolume: StorageVolume? {
        if let emulated = volumes.first(where: {
            $0.mountPath == "/storage/emulated" || $0.mountPath.hasPrefix("/storage/emulated")
        }) {
            return emulated
        }
        if let data = volumes.first(where: { $0.mountPath == "/data" }) { return data }
        return volumes.first
    }
}

public struct RemoteFileEntry: Identifiable, Hashable, Codable, Sendable {
    public var name: String
    public var path: String
    public var isDirectory: Bool
    public var isSymlink: Bool
    public var sizeBytes: Int64?
    public var modifiedAt: Date?
    public var permissions: String
    public var owner: String?
    public var group: String?

    public var id: String { path }

    public init(
        name: String,
        path: String,
        isDirectory: Bool,
        isSymlink: Bool = false,
        sizeBytes: Int64? = nil,
        modifiedAt: Date? = nil,
        permissions: String = "",
        owner: String? = nil,
        group: String? = nil
    ) {
        self.name = name
        self.path = path
        self.isDirectory = isDirectory
        self.isSymlink = isSymlink
        self.sizeBytes = sizeBytes
        self.modifiedAt = modifiedAt
        self.permissions = permissions
        self.owner = owner
        self.group = group
    }
}

public enum TransferDirection: String, Codable, Sendable {
    case upload
    case download

    public var label: String {
        switch self {
        case .upload: "Upload"
        case .download: "Download"
        }
    }
}

public struct TransferRecord: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var timestamp: Date
    public var deviceSerial: String
    public var direction: TransferDirection
    public var localPath: String
    public var remotePath: String
    public var byteCount: Int64
    public var success: Bool
    public var message: String?

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        deviceSerial: String,
        direction: TransferDirection,
        localPath: String,
        remotePath: String,
        byteCount: Int64,
        success: Bool,
        message: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.deviceSerial = deviceSerial
        self.direction = direction
        self.localPath = localPath
        self.remotePath = remotePath
        self.byteCount = byteCount
        self.success = success
        self.message = message
    }
}

// MARK: - Notifications

public struct AndroidNotification: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var packageName: String
    public var title: String?
    public var text: String?
    public var subText: String?
    public var channel: String?
    public var postedAt: Date?
    public var isOngoing: Bool
    public var contentAvailable: Bool

    public init(
        id: String,
        packageName: String,
        title: String? = nil,
        text: String? = nil,
        subText: String? = nil,
        channel: String? = nil,
        postedAt: Date? = nil,
        isOngoing: Bool = false,
        contentAvailable: Bool = true
    ) {
        self.id = id
        self.packageName = packageName
        self.title = title
        self.text = text
        self.subText = subText
        self.channel = channel
        self.postedAt = postedAt
        self.isOngoing = isOngoing
        self.contentAvailable = contentAvailable
    }
}

// MARK: - Activity & telemetry

public enum ActivityKind: String, Codable, Sendable, CaseIterable {
    case connection
    case pairing
    case transfer
    case screen
    case recording
    case clipboard
    case battery
    case system
    case error

    public var label: String {
        switch self {
        case .connection: "Connection"
        case .pairing: "Pairing"
        case .transfer: "Transfer"
        case .screen: "Screen"
        case .recording: "Recording"
        case .clipboard: "Clipboard"
        case .battery: "Battery"
        case .system: "System"
        case .error: "Error"
        }
    }

    public var symbolName: String {
        switch self {
        case .connection: "cable.connector"
        case .pairing: "lock.shield"
        case .transfer: "arrow.left.arrow.right"
        case .screen: "rectangle.on.rectangle"
        case .recording: "record.circle"
        case .clipboard: "doc.on.clipboard"
        case .battery: "battery.75percent"
        case .system: "gearshape"
        case .error: "exclamationmark.triangle"
        }
    }
}

public struct ActivityEvent: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var timestamp: Date
    public var deviceSerial: String?
    public var kind: ActivityKind
    public var title: String
    public var message: String
    public var success: Bool

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        deviceSerial: String? = nil,
        kind: ActivityKind,
        title: String,
        message: String = "",
        success: Bool = true
    ) {
        self.id = id
        self.timestamp = timestamp
        self.deviceSerial = deviceSerial
        self.kind = kind
        self.title = title
        self.message = message
        self.success = success
    }
}

public struct TelemetryPoint: Identifiable, Hashable, Codable, Sendable {
    public var timestamp: Date
    public var batteryLevel: Int?
    public var isCharging: Bool?
    public var cpuPercent: Double?
    public var memoryUsedBytes: Int64?
    public var memoryTotalBytes: Int64?
    public var storageUsedBytes: Int64?
    public var storageTotalBytes: Int64?

    public var id: Date { timestamp }

    public init(
        timestamp: Date = Date(),
        batteryLevel: Int? = nil,
        isCharging: Bool? = nil,
        cpuPercent: Double? = nil,
        memoryUsedBytes: Int64? = nil,
        memoryTotalBytes: Int64? = nil,
        storageUsedBytes: Int64? = nil,
        storageTotalBytes: Int64? = nil
    ) {
        self.timestamp = timestamp
        self.batteryLevel = batteryLevel
        self.isCharging = isCharging
        self.cpuPercent = cpuPercent
        self.memoryUsedBytes = memoryUsedBytes
        self.memoryTotalBytes = memoryTotalBytes
        self.storageUsedBytes = storageUsedBytes
        self.storageTotalBytes = storageTotalBytes
    }
}

// MARK: - Wireless / trusted devices

public struct MDNSService: Identifiable, Hashable, Codable, Sendable {
    public var name: String
    public var type: String
    public var host: String
    public var port: Int

    public var id: String { "\(name)|\(host):\(port)" }
    public var endpoint: String { "\(host):\(port)" }

    public var isConnectService: Bool {
        type.contains("_adb-tls-connect")
    }

    public var isPairingService: Bool {
        type.contains("_adb-tls-pairing")
    }

    public init(name: String, type: String, host: String, port: Int) {
        self.name = name
        self.type = type
        self.host = host
        self.port = port
    }
}

public struct TrustedDevice: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var displayName: String
    public var hardwareSerial: String?
    public var lastSerial: String
    public var model: String?
    public var isWireless: Bool
    public var endpoint: String?
    public var lastConnected: Date
    public var autoReconnect: Bool

    public init(
        id: UUID = UUID(),
        displayName: String,
        hardwareSerial: String? = nil,
        lastSerial: String,
        model: String? = nil,
        isWireless: Bool,
        endpoint: String? = nil,
        lastConnected: Date = Date(),
        autoReconnect: Bool = true
    ) {
        self.id = id
        self.displayName = displayName
        self.hardwareSerial = hardwareSerial
        self.lastSerial = lastSerial
        self.model = model
        self.isWireless = isWireless
        self.endpoint = endpoint
        self.lastConnected = lastConnected
        self.autoReconnect = autoReconnect
    }

    public func matches(_ summary: DeviceSummary) -> Bool {
        if summary.serial == lastSerial { return true }
        if let hardwareSerial, summary.serial.localizedCaseInsensitiveContains(hardwareSerial) { return true }
        if let hardwareSerial, summary.model?.localizedCaseInsensitiveContains(hardwareSerial) == true { return true }
        return false
    }
}

// MARK: - Widget snapshot

public struct WidgetSnapshot: Codable, Hashable, Sendable {
    public var deviceName: String
    public var model: String?
    public var androidVersion: String?
    public var connectionLabel: String
    public var isConnected: Bool
    public var batteryLevel: Int?
    public var isCharging: Bool
    public var cpuPercent: Double?
    public var memoryUsedBytes: Int64?
    public var memoryTotalBytes: Int64?
    public var storageUsedBytes: Int64?
    public var storageTotalBytes: Int64?
    public var uptimeSeconds: Double?
    public var lastConnection: Date?
    public var updatedAt: Date

    public init(
        deviceName: String,
        model: String? = nil,
        androidVersion: String? = nil,
        connectionLabel: String = "Offline",
        isConnected: Bool = false,
        batteryLevel: Int? = nil,
        isCharging: Bool = false,
        cpuPercent: Double? = nil,
        memoryUsedBytes: Int64? = nil,
        memoryTotalBytes: Int64? = nil,
        storageUsedBytes: Int64? = nil,
        storageTotalBytes: Int64? = nil,
        uptimeSeconds: Double? = nil,
        lastConnection: Date? = nil,
        updatedAt: Date = Date()
    ) {
        self.deviceName = deviceName
        self.model = model
        self.androidVersion = androidVersion
        self.connectionLabel = connectionLabel
        self.isConnected = isConnected
        self.batteryLevel = batteryLevel
        self.isCharging = isCharging
        self.cpuPercent = cpuPercent
        self.memoryUsedBytes = memoryUsedBytes
        self.memoryTotalBytes = memoryTotalBytes
        self.storageUsedBytes = storageUsedBytes
        self.storageTotalBytes = storageTotalBytes
        self.uptimeSeconds = uptimeSeconds
        self.lastConnection = lastConnection
        self.updatedAt = updatedAt
    }

    public var memoryUsageFraction: Double? {
        guard let memoryUsedBytes, let memoryTotalBytes, memoryTotalBytes > 0 else { return nil }
        return min(1, max(0, Double(memoryUsedBytes) / Double(memoryTotalBytes)))
    }

    public var storageUsageFraction: Double? {
        guard let storageUsedBytes, let storageTotalBytes, storageTotalBytes > 0 else { return nil }
        return min(1, max(0, Double(storageUsedBytes) / Double(storageTotalBytes)))
    }
}

public struct ScrcpyOptions: Hashable, Codable, Sendable {
    public var maxSize: Int?
    public var videoBitRate: Int?
    public var alwaysOnTop: Bool
    public var stayAwake: Bool
    public var turnScreenOff: Bool
    public var clipboardSync: Bool

    public init(
        maxSize: Int? = nil,
        videoBitRate: Int? = nil,
        alwaysOnTop: Bool = false,
        stayAwake: Bool = true,
        turnScreenOff: Bool = false,
        clipboardSync: Bool = false
    ) {
        self.maxSize = maxSize
        self.videoBitRate = videoBitRate
        self.alwaysOnTop = alwaysOnTop
        self.stayAwake = stayAwake
        self.turnScreenOff = turnScreenOff
        self.clipboardSync = clipboardSync
    }
}
