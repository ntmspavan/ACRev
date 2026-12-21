import Darwin
import Foundation
import ACRevCore
import ACRevIPC
import UserNotifications

// Background-only ACRev engine helper app entrypoint.
// Runs independently of the desktop window; delivers privacy-safe notifications when bundled.

private func parseMode(args: [String]) -> AppPaths.Mode {
    if args.contains("--demo") { return .demo }
    if args.contains("--dev") { return .dev }
    return .standard
}

private func flagValue(_ name: String, in args: [String]) -> String? {
    guard let idx = args.firstIndex(of: name), idx + 1 < args.count else { return nil }
    return args[idx + 1]
}

private func postPrivacySafeNotification(title: String, body: String) {
    // Only call UNUserNotificationCenter when running inside a real .app bundle
    guard Bundle.main.bundlePath.hasSuffix(".app") else { return }
    let center = UNUserNotificationCenter.current()
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    content.sound = .default
    let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
    center.add(request, withCompletionHandler: nil)
}

@main
struct ACRevEngineMain {
    static func main() async {
        let args = CommandLine.arguments
        let mode = parseMode(args: args)
        let homeOverride = flagValue("--home", in: args).map { URL(fileURLWithPath: $0, isDirectory: true) }
        let socketOverride = flagValue("--socket", in: args)
        let paths = AppPaths(mode: mode, overrideHome: homeOverride, overrideSocketPath: socketOverride)

        let expectedTeamID: String? = ProcessInfo.processInfo.environment["ACREV_EXPECTED_TEAM_ID"] ?? ProcessInfo.processInfo.environment["REVIEWOPS_EXPECTED_TEAM_ID"]

        final class StopGate: @unchecked Sendable {
            private let lock = NSLock()
            private var cont: CheckedContinuation<Void, Never>?
            private var signalled = false

            func wait() async {
                await withCheckedContinuation { continuation in
                    lock.withLock {
                        if signalled {
                            continuation.resume()
                        } else {
                            cont = continuation
                        }
                    }
                }
            }

            func signal() {
                let toResume: CheckedContinuation<Void, Never>? = lock.withLock {
                    signalled = true
                    let c = cont
                    cont = nil
                    return c
                }
                toResume?.resume()
            }
        }

        let stopGate = StopGate()
        let server: EngineServer
        do {
            server = try EngineServer(
                paths: paths,
                expectedTeamID: expectedTeamID,
                onNotification: { title, body in
                    postPrivacySafeNotification(title: title, body: body)
                },
                onStopRequested: {
                    stopGate.signal()
                }
            )
        } catch {
            fputs("ACRevEngine failed to initialize: \(error.localizedDescription)\n", stderr)
            exit(1)
        }

        signal(SIGPIPE, SIG_IGN)
        let sigQueue = DispatchQueue(label: "com.reviewops.engine.signals")
        let termSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: sigQueue)
        termSource.setEventHandler { stopGate.signal() }
        signal(SIGTERM, SIG_IGN)
        termSource.resume()

        let intSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: sigQueue)
        intSource.setEventHandler { stopGate.signal() }
        signal(SIGINT, SIG_IGN)
        intSource.resume()

        do {
            try await server.start()
        } catch {
            fputs("ACRevEngine failed to start: \(error.localizedDescription)\n", stderr)
            exit(1)
        }

        await stopGate.wait()
        await server.stop(persistStoppedState: true)
        withExtendedLifetime((termSource, intSource)) {}
    }
}
