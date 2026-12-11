import Foundation

public enum ExecutableLocator {
    /// Finds a tool in common locations. macOS GUI apps do not inherit the
    /// shell PATH, so Homebrew and Android SDK paths must be searched directly.
    public static func locate(_ name: String, overridePath: String? = nil) -> String? {
        let fileManager = FileManager.default

        if let overridePath {
            let expanded = (overridePath as NSString).expandingTildeInPath
            if isExecutable(expanded) { return expanded }
        }

        var candidates: [String] = [
            "/opt/homebrew/bin/\(name)",
            "/usr/local/bin/\(name)",
            "/usr/bin/\(name)",
            "/bin/\(name)"
        ]

        let home = fileManager.homeDirectoryForCurrentUser
        candidates.append(home.appendingPathComponent("Library/Android/sdk/platform-tools/\(name)").path)
        candidates.append(home.appendingPathComponent("Android/Sdk/platform-tools/\(name)").path)
        candidates.append(home.appendingPathComponent("Library/Android/sdk/platform-tools/\(name)").path)
        candidates.append(home.appendingPathComponent(".local/bin/\(name)").path)

        if name == "scrcpy" {
            candidates.append(home.appendingPathComponent("Library/Application Support/scrcpy/\(name)").path)
            candidates.append(home.appendingPathComponent(".local/share/scrcpy/\(name)").path)
        }

        if let pathValue = ProcessInfo.processInfo.environment["PATH"] {
            for directory in pathValue.split(separator: ":") {
                candidates.append(URL(fileURLWithPath: String(directory)).appendingPathComponent(name).path)
            }
        }

        for candidate in candidates where isExecutable(candidate) {
            return candidate
        }
        return nil
    }

    public static func isExecutable(_ path: String) -> Bool {
        guard !path.isEmpty else { return false }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
              !isDirectory.boolValue else { return false }
        return FileManager.default.isExecutableFile(atPath: path)
    }

    public static func homeRelativePath(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path.hasPrefix(home + "/") {
            return "~" + String(path.dropFirst(home.count))
        }
        return path
    }
}
