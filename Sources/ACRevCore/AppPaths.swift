import Foundation
import ACRevIPC

public struct AppPaths: Sendable {
    public enum Mode: String, Sendable {
        case standard
        case dev
        case demo
    }

    public let mode: Mode
    public let homeURL: URL
    public let databaseURL: URL
    public let configURL: URL
    public let devTokenURL: URL
    public let devSecretsURL: URL
    public let reposURL: URL
    public let worktreesURL: URL
    public let skillsURL: URL
    public let backupsURL: URL
    public let logsURL: URL
    public let socketPath: String

    public init(mode: Mode = .standard, overrideHome: URL? = nil, overrideSocketPath: String? = nil) {
        self.mode = mode
        let fm = FileManager.default
        let resolvedHome: URL
        if let overrideHome {
            resolvedHome = overrideHome
        } else if let envHome = (ProcessInfo.processInfo.environment["ACREV_HOME"] ?? ProcessInfo.processInfo.environment["REVIEWOPS_HOME"]), !envHome.isEmpty {
            resolvedHome = URL(fileURLWithPath: envHome, isDirectory: true)
        } else {
            let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
            switch mode {
            case .standard:
                let newHome = appSupport.appendingPathComponent("ACRev", isDirectory: true)
                let oldHome = appSupport.appendingPathComponent("ReviewOps", isDirectory: true)
                resolvedHome = !fm.fileExists(atPath: newHome.path) && fm.fileExists(atPath: oldHome.path) ? oldHome : newHome
            case .dev:
                resolvedHome = appSupport.appendingPathComponent("ACRev-Dev", isDirectory: true)
            case .demo:
                resolvedHome = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
                    .appendingPathComponent("acrev-demo-\(getuid())", isDirectory: true)
            }
        }

        self.homeURL = resolvedHome
        let oldDB = resolvedHome.appendingPathComponent("reviewops.db")
        self.databaseURL = fm.fileExists(atPath: oldDB.path) ? oldDB : resolvedHome.appendingPathComponent("acrev.db")
        self.configURL = resolvedHome.appendingPathComponent("config.json")
        self.devTokenURL = resolvedHome.appendingPathComponent("ipc.token")
        self.devSecretsURL = resolvedHome.appendingPathComponent("dev_secrets.json")
        self.reposURL = resolvedHome.appendingPathComponent("repos", isDirectory: true)
        self.worktreesURL = resolvedHome.appendingPathComponent("worktrees", isDirectory: true)
        self.skillsURL = resolvedHome.appendingPathComponent("skills", isDirectory: true)
        self.backupsURL = resolvedHome.appendingPathComponent("backups", isDirectory: true)

        if mode == .standard && overrideHome == nil {
            self.logsURL = URL(fileURLWithPath: NSHomeDirectory())
                .appendingPathComponent("Library/Logs/ACRev", isDirectory: true)
        } else {
            self.logsURL = resolvedHome.appendingPathComponent("logs", isDirectory: true)
        }

        if let overrideSocketPath, !overrideSocketPath.isEmpty {
            self.socketPath = overrideSocketPath
        } else {
            let preferred = resolvedHome.appendingPathComponent("d.sock").path
            if preferred.utf8.count <= 103 {
                self.socketPath = preferred
            } else {
                // Short deterministic fallback for long corporate usernames (Darwin sun_path <= 103 bytes)
                let shortDir = "/tmp/ro-\(getuid())-\(mode.rawValue)"
                self.socketPath = "\(shortDir)/d.sock"
            }
        }
    }

    public func ensureDirectories() throws {
        let fm = FileManager.default
        let dirs = [homeURL, reposURL, worktreesURL, skillsURL, backupsURL, logsURL]
        for dir in dirs {
            if !fm.fileExists(atPath: dir.path) {
                try fm.createDirectory(
                    at: dir,
                    withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700]
                )
            } else {
                _ = chmod(dir.path, 0o700)
            }
        }

        // Exclude repos & worktrees from Time Machine backups and Spotlight indexing
        for excluded in [reposURL, worktreesURL] {
            var mutableURL = excluded
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? mutableURL.setResourceValues(values)

            let marker = excluded.appendingPathComponent(".metadata_never_index")
            if !fm.fileExists(atPath: marker.path) {
                fm.createFile(atPath: marker.path, contents: Data(), attributes: [.posixPermissions: 0o600])
            }
        }

        let socketDir = (socketPath as NSString).deletingLastPathComponent
        try PeerAuthenticator.ensureSecureDirectory(at: socketDir)
    }

    public func readOrCreateDevToken() throws -> String {
        let fm = FileManager.default
        if fm.fileExists(atPath: devTokenURL.path),
            let existing = try? String(contentsOf: devTokenURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
            !existing.isEmpty
        {
            return existing
        }
        let token = UUID().uuidString.replacingOccurrences(of: "-", with: "") + UUID().uuidString.replacingOccurrences(of: "-", with: "")
        try token.write(to: devTokenURL, atomically: true, encoding: .utf8)
        _ = chmod(devTokenURL.path, 0o600)
        return token
    }

    public var desiredState: String {
        get {
            guard let data = try? Data(contentsOf: configURL),
                let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let state = obj["desired_state"] as? String
            else { return "running" }
            return state
        }
    }

    public func setDesiredState(_ state: String) throws {
        var obj: [String: Any] = [:]
        if let data = try? Data(contentsOf: configURL),
            let existing = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        {
            obj = existing
        }
        obj["desired_state"] = state
        let data = try JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: configURL, options: [.atomic])
        _ = chmod(configURL.path, 0o600)
    }

    public static func directorySizeBytes(at url: URL) -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                values.isRegularFile == true,
                let size = values.fileSize
            {
                total += Int64(size)
            }
        }
        return total
    }
}
