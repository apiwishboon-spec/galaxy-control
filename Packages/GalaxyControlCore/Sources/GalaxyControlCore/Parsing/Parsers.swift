import Foundation

// MARK: - adb devices -l

public enum AdbDevicesParser {
    public static func parse(_ output: String) -> [DeviceSummary] {
        var devices: [DeviceSummary] = []

        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            guard !line.hasPrefix("List of devices"),
                  !line.hasPrefix("* daemon"),
                  !line.hasPrefix("adb server"),
                  !line.hasPrefix("adb:") else { continue }

            let pieces = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard pieces.count >= 2 else { continue }

            let serial = String(pieces[0])
            let rawState = String(pieces[1])
            var attrs: [String: String] = [:]

            for piece in pieces.dropFirst(2) {
                let token = String(piece)
                guard let colon = token.firstIndex(of: ":") else { continue }
                let key = String(token[token.startIndex..<colon])
                let value = String(token[token.index(after: colon)...])
                if !key.isEmpty {
                    attrs[key] = value
                }
            }

            let state = DeviceState(rawADBState: rawState)
            var stateDetail: String?
            if rawState == "no" {
                stateDetail = "No permissions. Check USB cable and macOS ADB setup."
            }

            let isWireless = serial.contains("_adb-tls-connect._tcp")
                || (serial.contains(":") && !serial.hasPrefix("emulator-"))
            let connection: DeviceConnection
            if serial.hasPrefix("emulator-") {
                connection = .emulator
            } else if attrs["usb"] != nil {
                connection = .usb
            } else if isWireless {
                connection = .wireless
            } else {
                connection = .unknown
            }

            devices.append(
                DeviceSummary(
                    serial: serial,
                    state: state,
                    stateDetail: stateDetail,
                    model: attrs["model"],
                    product: attrs["product"],
                    device: attrs["device"],
                    transportID: attrs["transport_id"],
                    connection: connection
                )
            )
        }

        // USB devices first, then wireless, then unauthorized/offline entries.
        return devices.sorted { lhs, rhs in
            if lhs.state.isUsable != rhs.state.isUsable { return lhs.state.isUsable }
            if lhs.connection != rhs.connection {
                return connectionRank(lhs.connection) < connectionRank(rhs.connection)
            }
            return lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
        }
    }

    private static func connectionRank(_ connection: DeviceConnection) -> Int {
        switch connection {
        case .usb: 0
        case .wireless: 1
        case .emulator: 2
        case .unknown: 3
        }
    }
}

// MARK: - getprop

public enum GetPropParser {
    public static func parse(_ output: String) -> [String: String] {
        var props: [String: String] = [:]

        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.hasPrefix("["), let separator = line.range(of: "]: [") else { continue }
            let key = String(line[line.index(after: line.startIndex)..<separator.lowerBound])
            var value = String(line[separator.upperBound...])
            if value.hasSuffix("]") { value.removeLast() }
            props[key] = value
        }

        return props
    }
}

public enum DeviceDetailsParser {
    public static func parse(props: [String: String], display: DisplayInfo? = nil) -> DeviceDetails {
        func value(_ keys: String...) -> String? {
            for key in keys {
                if let value = props[key], !value.isEmpty, value != "unknown" {
                    return value
                }
            }
            return nil
        }

        let sdk = value("ro.build.version.sdk").flatMap(Int.init)
        let debuggable = value("ro.debuggable").map { $0 == "1" }

        return DeviceDetails(
            manufacturer: value("ro.product.manufacturer"),
            brand: value("ro.product.brand"),
            model: value("ro.product.model", "ro.product.marketname"),
            device: value("ro.product.device"),
            product: value("ro.product.name"),
            hardware: value("ro.hardware", "ro.boot.hardware"),
            board: value("ro.product.board", "ro.board.platform"),
            serialNumber: value("ro.serialno"),
            androidVersion: value("ro.build.version.release"),
            sdkInt: sdk,
            buildID: value("ro.build.display.id", "ro.build.id"),
            buildFingerprint: value("ro.build.fingerprint"),
            securityPatch: value("ro.build.version.security_patch"),
            abi: value("ro.product.cpu.abi"),
            supportedABIs: value("ro.product.cpu.abilist"),
            display: display,
            buildType: value("ro.build.type"),
            buildTags: value("ro.build.tags"),
            isDebuggable: debuggable,
            baseband: value("gsm.version.baseband")
        )
    }
}

// MARK: - wm size / wm density

public enum DisplayInfoParser {
    private static let sizeExpression = try? NSRegularExpression(pattern: "(\\d+)\\s*x\\s*(\\d+)", options: [.caseInsensitive])
    private static let densityExpression = try? NSRegularExpression(pattern: "(\\d+)", options: [])

    public static func parse(sizeOutput: String, densityOutput: String) -> DisplayInfo {
        var info = DisplayInfo()

        for rawLine in sizeOutput.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, let expression = sizeExpression else { continue }
            let isOverride = line.lowercased().hasPrefix("override")
            let range = NSRange(line.startIndex..<line.endIndex, in: line)
            guard let match = expression.firstMatch(in: line, range: range),
                  let firstRange = Range(match.range(at: 1), in: line),
                  let secondRange = Range(match.range(at: 2), in: line),
                  let width = Int(line[firstRange]),
                  let height = Int(line[secondRange]) else { continue }
            if isOverride {
                info.overrideWidth = width
                info.overrideHeight = height
            } else {
                info.width = width
                info.height = height
            }
        }

        for rawLine in densityOutput.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, let expression = densityExpression else { continue }
            let isOverride = line.lowercased().hasPrefix("override")
            let range = NSRange(line.startIndex..<line.endIndex, in: line)
            guard let match = expression.firstMatch(in: line, range: range),
                  let densityRange = Range(match.range(at: 1), in: line),
                  let density = Int(line[densityRange]) else { continue }
            if isOverride {
                info.overrideDensityDPI = density
            } else {
                info.densityDPI = density
            }
        }

        return info
    }
}

// MARK: - Battery

public enum BatteryParser {
    public static func parse(_ output: String, capturedAt: Date = Date()) -> BatterySnapshot? {
        var values: [String: String] = [:]

        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[line.startIndex..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty, !value.isEmpty else { continue }
            if values[key] == nil { values[key] = value }
        }

        guard let levelText = values["level"] ?? values["mbatterylevel"],
              let level = Int(levelText) else {
            return nil
        }

        let scale = Int(values["scale"] ?? "") ?? 100
        let statusCode = Int(values["status"] ?? values["mbatterystatus"] ?? "") ?? 1
        let status = BatteryStatus(code: statusCode)

        let powerSource: PowerSource
        if isTrue(values["ac powered"]) || isTrue(values["acpowered"]) {
            powerSource = .ac
        } else if isTrue(values["usb powered"]) || isTrue(values["usbpowered"]) {
            powerSource = .usb
        } else if isTrue(values["wireless powered"]) || isTrue(values["wirelesspowered"]) {
            powerSource = .wireless
        } else if isTrue(values["dock powered"]) || isTrue(values["dockpowered"]) {
            powerSource = .dock
        } else if status.isCharging {
            powerSource = .unknown
        } else {
            powerSource = .none
        }

        var temperature: Double?
        if let raw = Int(values["temperature"] ?? "") {
            temperature = raw > 100 ? Double(raw) / 10.0 : Double(raw)
        }

        var voltage: Double?
        if let raw = Double(values["voltage"] ?? "") {
            voltage = raw > 100 ? raw / 1000.0 : raw
        }

        var current: Double?
        if let raw = Double(values["current now"] ?? values["current_now"] ?? "") {
            current = raw / 1_000_000.0
        }

        var chargeCounter: Double?
        if let raw = Double(values["charge counter"] ?? values["charge_counter"] ?? "") {
            chargeCounter = raw / 1000.0
        }

        return BatterySnapshot(
            level: level,
            scale: scale,
            status: status,
            powerSource: powerSource,
            temperatureCelsius: temperature,
            voltageVolts: voltage,
            currentAmps: current,
            technology: values["technology"],
            chargeCounterMilliampHours: chargeCounter,
            capturedAt: capturedAt
        )
    }

    private static func isTrue(_ value: String?) -> Bool {
        guard let value else { return false }
        return value.caseInsensitiveCompare("true") == .orderedSame
            || value == "1"
            || value.caseInsensitiveCompare("yes") == .orderedSame
    }
}

// MARK: - /proc/meminfo

public struct MemInfoReading: Hashable, Sendable {
    public var memory: MemorySnapshot
    public var rawKilobytes: [String: Int64]

    public init(memory: MemorySnapshot, rawKilobytes: [String: Int64]) {
        self.memory = memory
        self.rawKilobytes = rawKilobytes
    }
}

public enum MemInfoParser {
    public static func parse(_ output: String) -> MemInfoReading? {
        var kilobytes: [String: Int64] = [:]

        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = String(line[line.startIndex..<colon])
            let valuePart = line[line.index(after: colon)...]
                .trimmingCharacters(in: .whitespaces)
                .replacingOccurrences(of: " kB", with: "")
            if let value = Int64(valuePart) {
                kilobytes[key] = value
            }
        }

        guard let totalKB = kilobytes["MemTotal"], totalKB > 0 else { return nil }
        let freeKB = kilobytes["MemFree"] ?? 0
        let cachedKB = kilobytes["Cached"] ?? 0
        let buffersKB = kilobytes["Buffers"] ?? 0
        let availableKB = kilobytes["MemAvailable"] ?? (freeKB + cachedKB + buffersKB)
        let usedKB = max(0, totalKB - availableKB)

        let memory = MemorySnapshot(
            totalBytes: totalKB * 1024,
            availableBytes: availableKB * 1024,
            usedBytes: usedKB * 1024,
            freeBytes: freeKB * 1024,
            cachedBytes: cachedKB * 1024,
            swapTotalBytes: (kilobytes["SwapTotal"] ?? 0) * 1024,
            swapFreeBytes: (kilobytes["SwapFree"] ?? 0) * 1024
        )

        return MemInfoReading(memory: memory, rawKilobytes: kilobytes)
    }
}

// MARK: - CPU

public struct CpuReading: Hashable, Sendable {
    public var percent: Double?
    public var loadAverage: [Double]

    public init(percent: Double?, loadAverage: [Double] = []) {
        self.percent = percent
        self.loadAverage = loadAverage
    }
}

public enum CpuUsageParser {
    private static let numberExpression = try? NSRegularExpression(pattern: "([0-9]+(?:\\.[0-9]+)?)\\s*%", options: [])

    public static func parse(_ output: String) -> CpuReading {
        var percent: Double?
        var load: [Double] = []

        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            let lowered = line.lowercased()

            if lowered.hasPrefix("load:") {
                let parts = line.dropFirst("Load:".count)
                    .split(separator: "/")
                    .compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
                if !parts.isEmpty { load = parts }
            }

            guard lowered.contains("cpu usage") || (lowered.contains("total") && lowered.contains("user")) else {
                continue
            }

            guard let expression = numberExpression else { continue }
            let range = NSRange(line.startIndex..<line.endIndex, in: line)
            let matches = expression.matches(in: line, range: range)
            let values = matches.compactMap { match -> Double? in
                guard let valueRange = Range(match.range(at: 1), in: line) else { return nil }
                return Double(line[valueRange])
            }
            guard !values.isEmpty else { continue }

            if lowered.contains("total") && !lowered.hasPrefix("cpu usage") {
                // Example: "12% TOTAL: 8% user + 3% kernel + 1% iowait"
                percent = values.first
            } else {
                percent = values.reduce(0, +)
            }
        }

        return CpuReading(percent: percent.map { min(100, max(0, $0)) }, loadAverage: load)
    }
}

// MARK: - Uptime

public enum UptimeParser {
    public static func parse(_ output: String) -> Double? {
        let first = output
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" })
            .first
        guard let first else { return nil }
        return Double(first)
    }
}

// MARK: - df

public enum DfParser {
    public static func parse(_ output: String, capturedAt: Date = Date()) -> StorageSnapshot {
        var volumes: [StorageVolume] = []
        var seen: Set<String> = []

        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.lowercased().hasPrefix("filesystem") else { continue }

            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count >= 6,
                  let blocks = Int64(parts[1]),
                  let used = Int64(parts[2]),
                  let available = Int64(parts[3]) else { continue }

            let mountPath = parts.dropFirst(5).joined(separator: " ")
            guard !seen.contains(mountPath) else { continue }
            seen.insert(mountPath)

            let totalBytes = blocks * 1024
            volumes.append(
                StorageVolume(
                    mountPath: mountPath,
                    filesystem: String(parts[0]),
                    totalBytes: totalBytes,
                    usedBytes: min(totalBytes, used * 1024),
                    availableBytes: available * 1024
                )
            )
        }

        return StorageSnapshot(volumes: volumes, capturedAt: capturedAt)
    }
}

// MARK: - ls -lA

public enum LsParser {
    private static let modernDate = try? NSRegularExpression(
        pattern: "^(\\d{4}-\\d{2}-\\d{2})\\s+(\\d{2}:\\d{2})(?::\\d{2}(?:\\.\\d+)?)?\\s+(.+)$",
        options: []
    )
    private static let legacyDate = try? NSRegularExpression(
        pattern: "^([A-Z][a-z]{2})\\s+(\\d{1,2})\\s+(\\d{2}:\\d{2})\\s+(.+)$",
        options: []
    )

    public static func parse(_ output: String, parentPath: String) -> [RemoteFileEntry] {
        var entries: [RemoteFileEntry] = []

        for rawLine in output.components(separatedBy: .newlines) {
            var line = rawLine.trimmingCharacters(in: .newlines)
            if line.hasSuffix("\r") { line.removeLast() }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("total ") else { continue }

            var remainder = trimmed[...]
            func takeField() -> String? {
                while let first = remainder.first, first == " " || first == "\t" {
                    remainder = remainder.dropFirst()
                }
                guard !remainder.isEmpty else { return nil }
                let end = remainder.firstIndex(where: { $0 == " " || $0 == "\t" }) ?? remainder.endIndex
                let field = String(remainder[..<end])
                remainder = remainder[end...]
                return field
            }

            guard let permissions = takeField(),
                  permissions.count >= 10,
                  let links = takeField(),
                  let owner = takeField(),
                  let group = takeField(),
                  let sizeText = takeField(),
                  !remainder.isEmpty else { continue }

            _ = links
            let remainderString = String(remainder).trimmingCharacters(in: .whitespaces)
            guard let (modifiedAt, name) = parseDateAndName(remainderString) else { continue }

            var cleanName = name
            var symlink = false
            if permissions.hasPrefix("l"), let arrow = cleanName.range(of: " -> ") {
                cleanName = String(cleanName[..<arrow.lowerBound])
                symlink = true
            }

            let isDirectory = permissions.hasPrefix("d")
            guard !cleanName.isEmpty, cleanName != ".", cleanName != ".." else { continue }

            let path: String
            if parentPath == "/" {
                path = "/" + cleanName
            } else {
                path = parentPath.hasSuffix("/") ? parentPath + cleanName : parentPath + "/" + cleanName
            }

            entries.append(
                RemoteFileEntry(
                    name: cleanName,
                    path: path,
                    isDirectory: isDirectory,
                    isSymlink: symlink,
                    sizeBytes: isDirectory ? nil : Int64(sizeText),
                    modifiedAt: modifiedAt,
                    permissions: permissions,
                    owner: owner,
                    group: group
                )
            )
        }

        return entries.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    private static func parseDateAndName(_ input: String) -> (Date?, String)? {
        let range = NSRange(input.startIndex..<input.endIndex, in: input)

        if let expression = modernDate, let match = expression.firstMatch(in: input, range: range),
           let dateRange = Range(match.range(at: 1), in: input),
           let timeRange = Range(match.range(at: 2), in: input),
           let nameRange = Range(match.range(at: 3), in: input) {
            let name = String(input[nameRange])
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd HH:mm"
            let date = formatter.date(from: "\(input[dateRange]) \(input[timeRange])")
            return (date, name)
        }

        if let expression = legacyDate, let match = expression.firstMatch(in: input, range: range),
           let monthRange = Range(match.range(at: 1), in: input),
           let dayRange = Range(match.range(at: 2), in: input),
           let timeRange = Range(match.range(at: 3), in: input),
           let nameRange = Range(match.range(at: 4), in: input) {
            let name = String(input[nameRange])
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "MMM d HH:mm yyyy"
            let year = Calendar.current.component(.year, from: Date())
            let date = formatter.date(from: "\(input[monthRange]) \(input[dayRange]) \(input[timeRange]) \(year)")
            return (date, name)
        }

        // Unknown date shape: preserve the file name rather than dropping the row.
        let parts = input.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
        if parts.count == 3 {
            return (nil, String(parts[2]))
        }
        return (nil, input)
    }
}

// MARK: - top / ps

public enum TopParser {
    private static let stateCharacters = Set("RSDZTIWL<X")

    public static func parse(_ output: String, limit: Int = 30) -> [RemoteProcess] {
        var processes: [RemoteProcess] = []

        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            let tokens = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard tokens.count >= 9,
                  let pid = Int(tokens[0]),
                  pid > 0 else { continue }

            var found = false
            for index in 7..<(tokens.count - 2) {
                let stateToken = tokens[index]
                guard let state = stateToken.first, stateCharacters.contains(state) else { continue }
                guard stateToken.count <= 2,
                      index + 4 < tokens.count,
                      let cpu = Double(tokens[index + 1]),
                      let memory = Double(tokens[index + 2]) else { continue }

                let name = tokens[(index + 4)...].joined(separator: " ")
                guard !name.isEmpty else { continue }

                processes.append(
                    RemoteProcess(
                        pid: pid,
                        user: tokens[1],
                        name: name,
                        cpuPercent: cpu,
                        memoryPercent: memory
                    )
                )
                found = true
                break
            }

            if found { continue }
        }

        processes.sort { ($0.cpuPercent ?? 0) > ($1.cpuPercent ?? 0) }
        return Array(processes.prefix(limit))
    }
}

public enum PsParser {
    public static func parse(_ output: String, limit: Int = 200) -> [RemoteProcess] {
        var processes: [RemoteProcess] = []

        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count == 3,
                  let pid = Int(parts[0]),
                  pid > 0 else { continue }
            processes.append(
                RemoteProcess(pid: pid, user: String(parts[1]), name: String(parts[2]))
            )
        }

        return Array(processes.prefix(limit))
    }
}

// MARK: - mdns

public enum MdnsParser {
    public static func parse(_ output: String) -> [MDNSService] {
        var services: [MDNSService] = []

        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty,
                  !line.lowercased().hasPrefix("list of discovered"),
                  !line.lowercased().hasPrefix("adb server"),
                  !line.lowercased().hasPrefix("error") else { continue }

            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard parts.count >= 3 else { continue }
            let name = parts[0]
            let type = parts[1]
            let endpoint = parts[2]
            guard type.contains("_adb-tls") else { continue }

            let trimmedEndpoint = endpoint.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            guard let colon = trimmedEndpoint.lastIndex(of: ":") else { continue }
            let host = String(trimmedEndpoint[..<colon])
                .trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            let portText = String(trimmedEndpoint[trimmedEndpoint.index(after: colon)...])
            guard let port = Int(portText), port > 0, !host.isEmpty else { continue }

            services.append(MDNSService(name: name, type: type, host: host, port: port))
        }

        return services
    }
}

// MARK: - dumpsys notification

public enum NotificationParser {
    private static let packageExpression = try? NSRegularExpression(pattern: "\\bpkg=([^\\s\\)]+)", options: [])
    private static let idExpression = try? NSRegularExpression(pattern: "\\bid=(-?\\d+)", options: [])
    private static let tagExpression = try? NSRegularExpression(pattern: "\\btag=([^,\\)\\s]+)", options: [])
    private static let whenExpression = try? NSRegularExpression(pattern: "\\bwhen=(\\d+)", options: [])
    private static let flagsExpression = try? NSRegularExpression(pattern: "\\bflags=0x([0-9a-fA-F]+)", options: [])

    private struct Draft {
        var packageName = ""
        var identifier = ""
        var tag: String?
        var title: String?
        var text: String?
        var subText: String?
        var channel: String?
        var whenMilliseconds: Double?
        var isOngoing = false
    }

    public static func parse(_ output: String) -> [AndroidNotification] {
        var results: [AndroidNotification] = []
        var current: Draft?
        var inNotificationList = !output.contains("Notification List:")

        func flush() {
            guard let draft = current, !draft.packageName.isEmpty else { return }
            let contentAvailable = draft.title != nil || draft.text != nil || draft.subText != nil
            let date = draft.whenMilliseconds.map { Date(timeIntervalSince1970: $0 / 1000.0) }
            let identifier = "\(draft.packageName)|\(draft.identifier)|\(draft.tag ?? "")"
            results.append(
                AndroidNotification(
                    id: identifier,
                    packageName: draft.packageName,
                    title: draft.title,
                    text: draft.text,
                    subText: draft.subText,
                    channel: draft.channel,
                    postedAt: date,
                    isOngoing: draft.isOngoing,
                    contentAvailable: contentAvailable
                )
            )
        }

        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            let lowered = line.lowercased()

            if lowered.hasPrefix("notification list") {
                inNotificationList = true
                continue
            }

            if inNotificationList,
               (lowered.hasPrefix("notification listeners:") || lowered.hasPrefix("ranking config:")
                || lowered.hasPrefix("notification groups:")) {
                break
            }

            guard inNotificationList else { continue }

            if line.hasPrefix("NotificationRecord(") {
                flush()
                var draft = Draft()
                if let value = firstCapture(packageExpression, in: line) { draft.packageName = value }
                if let value = firstCapture(idExpression, in: line) { draft.identifier = value }
                if let value = firstCapture(tagExpression, in: line) { draft.tag = value }
                if let value = firstCapture(whenExpression, in: line), let milliseconds = Double(value) {
                    draft.whenMilliseconds = milliseconds
                }
                if let value = firstCapture(flagsExpression, in: line), let flags = Int(value, radix: 16) {
                    draft.isOngoing = (flags & 0x2) != 0
                }
                current = draft
                continue
            }

            guard current != nil else { continue }

            if let value = notificationValue(line, key: "android.title") {
                current?.title = value
            } else if let value = notificationValue(line, key: "android.text") {
                current?.text = value
            } else if let value = notificationValue(line, key: "android.bigText") {
                if current?.text == nil { current?.text = value }
            } else if let value = notificationValue(line, key: "android.subText") {
                current?.subText = value
            } else if let value = notificationValue(line, key: "channelId") ?? notificationValue(line, key: "channel") {
                current?.channel = value
            } else if let value = firstCapture(whenExpression, in: line), let milliseconds = Double(value),
                      current?.whenMilliseconds == nil {
                current?.whenMilliseconds = milliseconds
            }
        }

        flush()

        var seen: Set<String> = []
        return results
            .filter { result in
                if seen.contains(result.id) { return false }
                seen.insert(result.id)
                return true
            }
            .sorted { ($0.postedAt ?? .distantPast) > ($1.postedAt ?? .distantPast) }
    }

    private static func notificationValue(_ line: String, key: String) -> String? {
        guard line.hasPrefix(key + "=") else { return nil }
        var value = String(line.dropFirst(key.count + 1)).trimmingCharacters(in: .whitespaces)
        if value == "null" { return nil }
        if value.hasPrefix("String (") && value.hasSuffix(")") {
            value = String(value.dropFirst("String (".count).dropLast())
        }
        if value.hasPrefix("String[") {
            return value
        }
        return value.isEmpty ? nil : value
    }

    private static func firstCapture(_ expression: NSRegularExpression?, in text: String) -> String? {
        guard let expression else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = expression.firstMatch(in: text, range: range),
              let captureRange = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[captureRange])
    }
}

// MARK: - Shell quoting

public enum ShellQuote {
    /// Quotes a string for Android's toybox shell using single quotes.
    public static func quote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Android's `input text` command uses `%s` for spaces and does not
    /// reliably handle newlines. Returns nil when the text cannot be sent.
    public static func inputTextArgument(_ text: String) -> String? {
        guard !text.isEmpty,
              text.count <= 2_000,
              !text.contains("\n"),
              !text.contains("\r") else { return nil }
        let encoded = text.replacingOccurrences(of: " ", with: "%s")
        return quote(encoded)
    }
}
