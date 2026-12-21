import Foundation
import IOKit.pwr_mgt
import Network

/// Monitors macOS reachability (`NWPathMonitor`) and manages opt-in `IOPMAssertion`
/// sleep prevention strictly while review jobs are actively running.
public final class PowerAndNetworkMonitor: @unchecked Sendable {
    private let pathMonitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.reviewops.monitor")
    private let lock = NSLock()
    private var isReachable = true
    private var sleepAssertionID: IOPMAssertionID = 0
    private var assertionActive = false
    public var onConnectivityChanged: (@Sendable (Bool) -> Void)?

    public init() {}

    public func start() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let reachable = (path.status == .satisfied)
            let callback: (@Sendable (Bool) -> Void)? = self?.lock.withLock {
                self?.isReachable = reachable
                return self?.onConnectivityChanged
            }
            callback?(reachable)
        }
        pathMonitor.start(queue: queue)
    }

    public func stop() {
        pathMonitor.cancel()
        releaseSleepAssertion()
    }

    public var networkAvailable: Bool {
        lock.withLock { isReachable }
    }

    /// Acquires `PreventUserIdleSystemSleep` ONLY when explicitly authorized by the user AND jobs are active.
    public func updateSleepAssertion(enabledByUser: Bool, hasActiveJobs: Bool) {
        if enabledByUser && hasActiveJobs {
            acquireSleepAssertion()
        } else {
            releaseSleepAssertion()
        }
    }

    private func acquireSleepAssertion() {
        lock.withLock {
            guard !assertionActive else { return }
            var id: IOPMAssertionID = 0
            let reason = "ReviewOps active PR/MR review job in progress" as CFString
            let res = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                reason,
                &id
            )
            if res == kIOReturnSuccess {
                sleepAssertionID = id
                assertionActive = true
            }
        }
    }

    private func releaseSleepAssertion() {
        lock.withLock {
            guard assertionActive else { return }
            IOPMAssertionRelease(sleepAssertionID)
            sleepAssertionID = 0
            assertionActive = false
        }
    }
}
