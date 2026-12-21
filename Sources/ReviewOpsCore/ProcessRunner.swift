import Darwin
import Foundation

public struct ProcessResult: Sendable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String
    public let timedOut: Bool
    public let durationMs: Int
}

public enum ProcessRunnerError: Error, LocalizedError, Sendable {
    case spawnFailed(String)
    case binaryNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .spawnFailed(let msg): "Process spawn failed: \(msg)"
        case .binaryNotFound(let path): "Executable not found or not executable: \(path)"
        }
    }
}

/// Hardened `posix_spawn` subprocess runner with `POSIX_SPAWN_CLOEXEC_DEFAULT`,
/// dedicated process group (`POSIX_SPAWN_SETPGROUP`), scrubbed environment allowlist,
/// hard execution timeout, and process-group SIGTERM → SIGKILL reaping.
public enum ProcessRunner {
    public static func run(
        executable: String,
        arguments: [String],
        currentDirectory: String? = nil,
        environment: [String: String] = ["PATH": "/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin", "LC_ALL": "C"],
        timeoutSeconds: Double = 60,
        maxOutputBytes: Int = 8 * 1024 * 1024
    ) throws -> ProcessResult {
        guard FileManager.default.isExecutableFile(atPath: executable) else {
            throw ProcessRunnerError.binaryNotFound(executable)
        }

        let startTime = DispatchTime.now()
        var stdoutPipe: [Int32] = [-1, -1]
        var stderrPipe: [Int32] = [-1, -1]
        guard pipe(&stdoutPipe) == 0, pipe(&stderrPipe) == 0 else {
            throw ProcessRunnerError.spawnFailed("pipe() failed")
        }

        var fileActions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&fileActions)
        defer { posix_spawn_file_actions_destroy(&fileActions) }

        posix_spawn_file_actions_adddup2(&fileActions, stdoutPipe[1], STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&fileActions, stderrPipe[1], STDERR_FILENO)
        posix_spawn_file_actions_addopen(&fileActions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addclose(&fileActions, stdoutPipe[0])
        posix_spawn_file_actions_addclose(&fileActions, stdoutPipe[1])
        posix_spawn_file_actions_addclose(&fileActions, stderrPipe[0])
        posix_spawn_file_actions_addclose(&fileActions, stderrPipe[1])
        if let cwd = currentDirectory {
            cwd.withCString { cStr in
                _ = posix_spawn_file_actions_addchdir_np(&fileActions, cStr)
            }
        }

        var attrs: posix_spawnattr_t?
        posix_spawnattr_init(&attrs)
        defer { posix_spawnattr_destroy(&attrs) }
        posix_spawnattr_setflags(&attrs, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETPGROUP))
        posix_spawnattr_setpgroup(&attrs, 0)

        let argvStrings = [executable] + arguments
        let envStrings = environment.map { "\($0.key)=\($0.value)" }

        var argv: [UnsafeMutablePointer<CChar>?] = argvStrings.map { strdup($0) }
        argv.append(nil)
        defer { for ptr in argv { free(ptr) } }

        var envp: [UnsafeMutablePointer<CChar>?] = envStrings.map { strdup($0) }
        envp.append(nil)
        defer { for ptr in envp { free(ptr) } }

        var pid: pid_t = 0
        let spawnStatus = posix_spawn(&pid, executable, &fileActions, &attrs, &argv, &envp)
        close(stdoutPipe[1])
        close(stderrPipe[1])

        guard spawnStatus == 0 else {
            close(stdoutPipe[0])
            close(stderrPipe[0])
            throw ProcessRunnerError.spawnFailed(String(cString: strerror(spawnStatus)))
        }

        let group = DispatchGroup()
        final class DataBox: @unchecked Sendable { var data = Data() }
        let outBox = DataBox()
        let errBox = DataBox()

        let stdoutReadFD = stdoutPipe[0]
        let stderrReadFD = stderrPipe[0]

        group.enter()
        DispatchQueue.global(qos: .utility).async {
            outBox.data = drain(fd: stdoutReadFD, maxBytes: maxOutputBytes)
            close(stdoutReadFD)
            group.leave()
        }

        group.enter()
        DispatchQueue.global(qos: .utility).async {
            errBox.data = drain(fd: stderrReadFD, maxBytes: maxOutputBytes)
            close(stderrReadFD)
            group.leave()
        }

        var timedOut = false
        var exitCode: Int32 = -1
        let deadline = Date().addingTimeInterval(timeoutSeconds)

        while true {
            var status: Int32 = 0
            let w = waitpid(pid, &status, WNOHANG)
            if w == pid {
                if (status & 0x7f) == 0 {
                    exitCode = (status >> 8) & 0xff
                } else {
                    exitCode = 128 + (status & 0x7f)
                }
                break
            } else if w < 0 {
                break
            }

            if Date() >= deadline {
                timedOut = true
                _ = kill(-pid, SIGTERM)
                usleep(150_000)
                _ = kill(-pid, SIGKILL)
                var finalStatus: Int32 = 0
                _ = waitpid(pid, &finalStatus, 0)
                exitCode = 124
                break
            }
            usleep(15_000)
        }

        // Reap any remaining children in the spawned process group
        _ = kill(-pid, SIGKILL)
        _ = group.wait(timeout: .now() + 2.0)

        let elapsedMs = Int((DispatchTime.now().uptimeNanoseconds - startTime.uptimeNanoseconds) / 1_000_000)
        return ProcessResult(
            exitCode: exitCode,
            stdout: String(decoding: outBox.data, as: UTF8.self),
            stderr: String(decoding: errBox.data, as: UTF8.self),
            timedOut: timedOut,
            durationMs: elapsedMs
        )
    }

    /// Reads Darwin `ri_phys_footprint` (matches Activity Monitor memory footprint far better than RSS).
    public static func currentPhysicalFootprintMB() -> Double {
        var rusage = rusage_info_v4()
        let ok = withUnsafeMutablePointer(to: &rusage) { ptr in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { ri in
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, ri)
            }
        }
        guard ok == 0 else { return 0 }
        return Double(rusage.ri_phys_footprint) / (1024.0 * 1024.0)
    }

    private static func drain(fd: Int32, maxBytes: Int) -> Data {
        var out = Data()
        var buf = [UInt8](repeating: 0, count: 16384)
        while true {
            let n = read(fd, &buf, buf.count)
            if n <= 0 { break }
            if out.count < maxBytes {
                let take = min(n, maxBytes - out.count)
                out.append(contentsOf: buf[0..<take])
            }
        }
        return out
    }
}
