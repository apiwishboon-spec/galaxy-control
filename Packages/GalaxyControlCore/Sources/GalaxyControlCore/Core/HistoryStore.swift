import Foundation
import SQLite3

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public enum HistoryStoreError: Error, LocalizedError, Sendable {
    case openFailed(String)
    case sqlite(String)
    case invalidRecord

    public var errorDescription: String? {
        switch self {
        case .openFailed(let message): "Could not open history database: \(message)"
        case .sqlite(let message): "History database error: \(message)"
        case .invalidRecord: "History contains an invalid record."
        }
    }
}

/// Local-only history for telemetry, connection events and file transfers.
/// Records are kept in a SQLite database in Application Support and pruned
/// according to the user's retention setting.
public actor HistoryStore {
    private var db: OpaquePointer?
    public let url: URL

    public init(url: URL) throws {
        self.url = url
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        var pointer: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(url.path, &pointer, flags, nil) == SQLITE_OK, let pointer else {
            let message = pointer.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
            sqlite3_close(pointer)
            throw HistoryStoreError.openFailed(message)
        }

        self.db = pointer
        sqlite3_busy_timeout(pointer, 2_000)
        try Self.execute("PRAGMA journal_mode=WAL;", on: pointer)
        try Self.execute("PRAGMA synchronous=NORMAL;", on: pointer)
        try Self.migrate(pointer)
    }

    deinit {
        sqlite3_close(db)
    }

    public static func defaultURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base
            .appendingPathComponent("GalaxyControl", isDirectory: true)
            .appendingPathComponent("history.sqlite")
    }

    // MARK: - Schema

    private static func migrate(_ db: OpaquePointer) throws {
        try execute("""
        CREATE TABLE IF NOT EXISTS telemetry (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            serial TEXT NOT NULL,
            timestamp REAL NOT NULL,
            battery_level INTEGER,
            charging INTEGER,
            cpu REAL,
            ram_used INTEGER,
            ram_total INTEGER,
            storage_used INTEGER,
            storage_total INTEGER
        );
        CREATE INDEX IF NOT EXISTS idx_telemetry_serial_time
            ON telemetry(serial, timestamp);

        CREATE TABLE IF NOT EXISTS events (
            id TEXT PRIMARY KEY,
            timestamp REAL NOT NULL,
            serial TEXT,
            kind TEXT NOT NULL,
            title TEXT NOT NULL,
            message TEXT NOT NULL,
            success INTEGER NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_events_time ON events(timestamp);
        CREATE INDEX IF NOT EXISTS idx_events_kind_time ON events(kind, timestamp);

        CREATE TABLE IF NOT EXISTS transfers (
            id TEXT PRIMARY KEY,
            timestamp REAL NOT NULL,
            serial TEXT NOT NULL,
            direction TEXT NOT NULL,
            local_path TEXT NOT NULL,
            remote_path TEXT NOT NULL,
            byte_count INTEGER NOT NULL,
            success INTEGER NOT NULL,
            message TEXT
        );
        CREATE INDEX IF NOT EXISTS idx_transfers_time ON transfers(timestamp);
        """, on: db)
    }

    // MARK: - Writes

    public func insertTelemetry(_ point: TelemetryPoint, serial: String) throws {
        let statement = try prepare("""
        INSERT INTO telemetry
            (serial, timestamp, battery_level, charging, cpu, ram_used, ram_total, storage_used, storage_total)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
        """)
        defer { sqlite3_finalize(statement) }

        bindText(statement, 1, serial)
        sqlite3_bind_double(statement, 2, point.timestamp.timeIntervalSince1970)
        bindOptionalInt(statement, 3, point.batteryLevel)
        if let charging = point.isCharging {
            sqlite3_bind_int(statement, 4, charging ? 1 : 0)
        } else {
            sqlite3_bind_null(statement, 4)
        }
        bindOptionalDouble(statement, 5, point.cpuPercent)
        bindOptionalInt64(statement, 6, point.memoryUsedBytes)
        bindOptionalInt64(statement, 7, point.memoryTotalBytes)
        bindOptionalInt64(statement, 8, point.storageUsedBytes)
        bindOptionalInt64(statement, 9, point.storageTotalBytes)

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw HistoryStoreError.sqlite(String(cString: sqlite3_errmsg(db)))
        }
    }

    public func insertEvent(_ event: ActivityEvent) throws {
        let statement = try prepare("""
        INSERT OR REPLACE INTO events
            (id, timestamp, serial, kind, title, message, success)
        VALUES (?, ?, ?, ?, ?, ?, ?);
        """)
        defer { sqlite3_finalize(statement) }

        bindText(statement, 1, event.id.uuidString)
        sqlite3_bind_double(statement, 2, event.timestamp.timeIntervalSince1970)
        bindText(statement, 3, event.deviceSerial)
        bindText(statement, 4, event.kind.rawValue)
        bindText(statement, 5, event.title)
        bindText(statement, 6, event.message)
        sqlite3_bind_int(statement, 7, event.success ? 1 : 0)

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw HistoryStoreError.sqlite(String(cString: sqlite3_errmsg(db)))
        }
    }

    public func insertTransfer(_ transfer: TransferRecord) throws {
        let statement = try prepare("""
        INSERT OR REPLACE INTO transfers
            (id, timestamp, serial, direction, local_path, remote_path, byte_count, success, message)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
        """)
        defer { sqlite3_finalize(statement) }

        bindText(statement, 1, transfer.id.uuidString)
        sqlite3_bind_double(statement, 2, transfer.timestamp.timeIntervalSince1970)
        bindText(statement, 3, transfer.deviceSerial)
        bindText(statement, 4, transfer.direction.rawValue)
        bindText(statement, 5, transfer.localPath)
        bindText(statement, 6, transfer.remotePath)
        sqlite3_bind_int64(statement, 7, transfer.byteCount)
        sqlite3_bind_int(statement, 8, transfer.success ? 1 : 0)
        bindText(statement, 9, transfer.message)

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw HistoryStoreError.sqlite(String(cString: sqlite3_errmsg(db)))
        }
    }

    // MARK: - Reads

    public func telemetry(serial: String, since: Date = .distantPast, limit: Int = 2_000) throws -> [TelemetryPoint] {
        let statement = try prepare("""
        SELECT * FROM (
            SELECT timestamp, battery_level, charging, cpu, ram_used, ram_total, storage_used, storage_total
            FROM telemetry
            WHERE serial = ? AND timestamp >= ?
            ORDER BY timestamp DESC
            LIMIT ?
        ) ORDER BY timestamp ASC;
        """)
        defer { sqlite3_finalize(statement) }

        bindText(statement, 1, serial)
        sqlite3_bind_double(statement, 2, since.timeIntervalSince1970)
        sqlite3_bind_int(statement, 3, Int32(max(1, limit)))

        var points: [TelemetryPoint] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            points.append(
                TelemetryPoint(
                    timestamp: Date(timeIntervalSince1970: sqlite3_column_double(statement, 0)),
                    batteryLevel: optionalInt(statement, 1),
                    isCharging: optionalInt(statement, 2).map { $0 != 0 },
                    cpuPercent: optionalDouble(statement, 3),
                    memoryUsedBytes: optionalInt64(statement, 4),
                    memoryTotalBytes: optionalInt64(statement, 5),
                    storageUsedBytes: optionalInt64(statement, 6),
                    storageTotalBytes: optionalInt64(statement, 7)
                )
            )
        }
        return points
    }

    public func events(limit: Int = 300, kind: ActivityKind? = nil) throws -> [ActivityEvent] {
        let sql: String
        if kind != nil {
            sql = """
            SELECT id, timestamp, serial, kind, title, message, success
            FROM events WHERE kind = ? ORDER BY timestamp DESC LIMIT ?;
            """
        } else {
            sql = """
            SELECT id, timestamp, serial, kind, title, message, success
            FROM events ORDER BY timestamp DESC LIMIT ?;
            """
        }

        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }

        var index: Int32 = 1
        if let kind {
            bindText(statement, index, kind.rawValue)
            index += 1
        }
        sqlite3_bind_int(statement, index, Int32(max(1, limit)))

        var results: [ActivityEvent] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let idText = text(statement, 0),
                  let kindText = text(statement, 3),
                  let kind = ActivityKind(rawValue: kindText) else { continue }
            results.append(
                ActivityEvent(
                    id: UUID(uuidString: idText) ?? UUID(),
                    timestamp: Date(timeIntervalSince1970: sqlite3_column_double(statement, 1)),
                    deviceSerial: text(statement, 2),
                    kind: kind,
                    title: text(statement, 4) ?? "",
                    message: text(statement, 5) ?? "",
                    success: sqlite3_column_int(statement, 6) != 0
                )
            )
        }
        return results
    }

    public func transfers(limit: Int = 200) throws -> [TransferRecord] {
        let statement = try prepare("""
        SELECT id, timestamp, serial, direction, local_path, remote_path, byte_count, success, message
        FROM transfers ORDER BY timestamp DESC LIMIT ?;
        """)
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int(statement, 1, Int32(max(1, limit)))

        var records: [TransferRecord] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let idText = text(statement, 0),
                  let directionText = text(statement, 3),
                  let direction = TransferDirection(rawValue: directionText) else { continue }
            records.append(
                TransferRecord(
                    id: UUID(uuidString: idText) ?? UUID(),
                    timestamp: Date(timeIntervalSince1970: sqlite3_column_double(statement, 1)),
                    deviceSerial: text(statement, 2) ?? "",
                    direction: direction,
                    localPath: text(statement, 4) ?? "",
                    remotePath: text(statement, 5) ?? "",
                    byteCount: sqlite3_column_int64(statement, 6),
                    success: sqlite3_column_int(statement, 7) != 0,
                    message: text(statement, 8)
                )
            )
        }
        return records
    }

    // MARK: - Maintenance

    public func prune(olderThanDays days: Int) throws {
        let cutoff = Date().addingTimeInterval(-Double(max(1, days)) * 86_400).timeIntervalSince1970
        for table in ["telemetry", "events", "transfers"] {
            let statement = try prepare("DELETE FROM \(table) WHERE timestamp < ?;")
            defer { sqlite3_finalize(statement) }
            sqlite3_bind_double(statement, 1, cutoff)
            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw HistoryStoreError.sqlite(String(cString: sqlite3_errmsg(db)))
            }
        }
    }

    public func clearHistory() throws {
        try execute("DELETE FROM telemetry; DELETE FROM events; DELETE FROM transfers; VACUUM;")
    }

    public func databaseSizeBytes() -> Int64 {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber else { return 0 }
        return size.int64Value
    }

    // MARK: - SQLite helpers

    private func execute(_ sql: String) throws {
        guard let db else { throw HistoryStoreError.openFailed("database is closed") }
        try Self.execute(sql, on: db)
    }

    private static func execute(_ sql: String, on db: OpaquePointer) throws {
        var errorMessage: UnsafeMutablePointer<Int8>?
        let result = sqlite3_exec(db, sql, nil, nil, &errorMessage)
        guard result == SQLITE_OK else {
            let message = errorMessage.map { String(cString: $0) } ?? String(cString: sqlite3_errmsg(db))
            sqlite3_free(errorMessage)
            throw HistoryStoreError.sqlite(message)
        }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer {
        guard let db else { throw HistoryStoreError.openFailed("database is closed") }
        var statement: OpaquePointer?
        let result = sqlite3_prepare_v2(db, sql, -1, &statement, nil)
        guard result == SQLITE_OK, let statement else {
            throw HistoryStoreError.sqlite(String(cString: sqlite3_errmsg(db)))
        }
        return statement
    }

    private func bindText(_ statement: OpaquePointer, _ index: Int32, _ value: String?) {
        if let value {
            sqlite3_bind_text(statement, index, value, -1, sqliteTransient)
        } else {
            sqlite3_bind_null(statement, index)
        }
    }

    private func bindOptionalInt(_ statement: OpaquePointer, _ index: Int32, _ value: Int?) {
        if let value {
            sqlite3_bind_int64(statement, index, Int64(value))
        } else {
            sqlite3_bind_null(statement, index)
        }
    }

    private func bindOptionalInt64(_ statement: OpaquePointer, _ index: Int32, _ value: Int64?) {
        if let value {
            sqlite3_bind_int64(statement, index, value)
        } else {
            sqlite3_bind_null(statement, index)
        }
    }

    private func bindOptionalDouble(_ statement: OpaquePointer, _ index: Int32, _ value: Double?) {
        if let value {
            sqlite3_bind_double(statement, index, value)
        } else {
            sqlite3_bind_null(statement, index)
        }
    }

    private func text(_ statement: OpaquePointer, _ index: Int32) -> String? {
        guard sqlite3_column_type(statement, index) != SQLITE_NULL,
              let pointer = sqlite3_column_text(statement, index) else { return nil }
        return String(cString: pointer)
    }

    private func optionalInt(_ statement: OpaquePointer, _ index: Int32) -> Int? {
        guard sqlite3_column_type(statement, index) != SQLITE_NULL else { return nil }
        return Int(sqlite3_column_int64(statement, index))
    }

    private func optionalInt64(_ statement: OpaquePointer, _ index: Int32) -> Int64? {
        guard sqlite3_column_type(statement, index) != SQLITE_NULL else { return nil }
        return sqlite3_column_int64(statement, index)
    }

    private func optionalDouble(_ statement: OpaquePointer, _ index: Int32) -> Double? {
        guard sqlite3_column_type(statement, index) != SQLITE_NULL else { return nil }
        return sqlite3_column_double(statement, index)
    }
}
