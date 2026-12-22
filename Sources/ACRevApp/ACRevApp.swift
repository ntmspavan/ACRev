import AppKit
import ServiceManagement
import SwiftUI
import UserNotifications

/// AppDelegate owns the privacy-safe AppKit `NSStatusItem` + `NSPopover` menu bar extra
/// (avoiding SwiftUI MenuBarExtra(.window) arrow/focus quirks) and keeps the background engine alive
/// when the main window closes.
@MainActor
final class ACRevAppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    var store: AppStore?
    var onOpenMainWindow: (() -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        setupMenuBarItem()
        checkAppTranslocationIfNeeded()
        if Bundle.main.bundlePath.hasSuffix(".app") {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Closing the desktop window MUST NOT terminate active reviews or the background service.
        false
    }

    private func setupMenuBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "chevron.left.forwardslash.chevron.right", accessibilityDescription: "ACRev")
            button.action = #selector(togglePopover(_:))
            button.target = self
        }
        self.statusItem = item
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        guard let button = statusItem?.button, let store else { return }
        if popover == nil {
            let pop = NSPopover()
            pop.behavior = .transient
            pop.contentSize = NSSize(width: 300, height: 270)
            pop.contentViewController = NSHostingController(
                rootView: MenuBarPopoverView(store: store) { [weak self] in
                    pop.performClose(nil)
                    self?.onOpenMainWindow?()
                }
            )
            self.popover = pop
        }
        if popover?.isShown == true {
            popover?.performClose(sender)
        } else {
            popover?.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    private func checkAppTranslocationIfNeeded() {
        let path = Bundle.main.bundlePath
        if path.contains("AppTranslocation") || path.hasPrefix("/Volumes/") {
            let alert = NSAlert()
            alert.messageText = "Move ACRev to Applications"
            alert.informativeText = "ACRev is running from a disk image or translocated path. Move it to /Applications to enable Launch at Login and reliable background reviews."
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }
}

/// Privacy-safe Menu Bar popover: NEVER displays confidential repository names or findings by default.
struct MenuBarPopoverView: View {
    @Bindable var store: AppStore
    let openMainWindow: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ACRevEmblem(size: 22)
                ACRevWordmarkText(size: 15, primaryColor: .primary)
                Spacer()
                Text(store.serviceStatus.running ? (store.serviceStatus.paused ? "Paused" : "Running") : "Stopped")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(store.serviceStatus.running ? .green : .red)
            }

            Divider()

            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                GridRow {
                    Text("Active Reviews").foregroundStyle(.secondary)
                    Text("\(store.serviceStatus.activeReviews)").fontWeight(.semibold).monospacedDigit()
                }
                GridRow {
                    Text("Awaiting Approval").foregroundStyle(.secondary)
                    Text("\(store.serviceStatus.awaitingApproval)").fontWeight(.semibold).foregroundStyle(.orange).monospacedDigit()
                }
                GridRow {
                    Text("Failed / Partial").foregroundStyle(.secondary)
                    Text("\(store.serviceStatus.failedReviews)").fontWeight(.semibold).foregroundStyle(.red).monospacedDigit()
                }
            }
            .font(.subheadline)

            Divider()

            Button("Open ACRev") { openMainWindow() }
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity)

            HStack {
                Button("Start Review") {
                    openMainWindow()
                    store.showBatchSheet = true
                }
                Button(store.serviceStatus.paused ? "Resume" : "Pause") {
                    Task { await store.toggleQueuePause() }
                }
            }
            .frame(maxWidth: .infinity)

            Button("Stop Background Service", role: .destructive) {
                Task { await store.stopBackgroundService() }
            }
            .controlSize(.small)
            .frame(maxWidth: .infinity)
        }
        .padding(14)
        .frame(width: 280)
    }
}

@main
struct ACRevApp: App {
    @NSApplicationDelegateAdaptor(ACRevAppDelegate.self) var appDelegate
    @State private var store = AppStore()
    @State private var palette = CommandPaletteController()
    @State private var didOpenRuntimeSettings = false
    @Environment(\.openSettings) private var openSettings

    var body: some Scene {
        WindowGroup("ACRev") {
            MainWorkspaceView(store: store) {
                palette.toggle(store: store, openSettings: { openSettings() })
            }
            .frame(minWidth: 1080, minHeight: 700)
            .onAppear {
                appDelegate.store = store
                appDelegate.onOpenMainWindow = {
                    NSApp.activate(ignoringOtherApps: true)
                    if let win = NSApp.windows.first { win.makeKeyAndOrderFront(nil) }
                }
                if CommandLine.arguments.contains("--runtime-settings"), !didOpenRuntimeSettings {
                    didOpenRuntimeSettings = true
                    Task { @MainActor in openSettings() }
                }
            }
            .onOpenURL { url in
                Task { await store.handleDeepLink(url) }
            }
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Batch PR/MR Review…") {
                    store.showBatchSheet = true
                }
                .keyboardShortcut("n", modifiers: .command)
            }
            CommandMenu("ACRev") {
                Button("Command Palette…") {
                    palette.toggle(store: store, openSettings: { openSettings() })
                }
                .keyboardShortcut("k", modifiers: .command)

                Button("Launch Offline Demo + Tour") {
                    Task { await store.launchDemoWorkspace(withTour: true) }
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])

                Divider()

                Button(store.serviceStatus.paused ? "Resume Review Queue" : "Pause Review Queue") {
                    Task { await store.toggleQueuePause() }
                }
                Button("Stop Background Service") {
                    Task { await store.stopBackgroundService() }
                }
            }
        }

        // Detachable review window for multi-monitor PR comparisons
        WindowGroup("Review Detail", for: String.self) { $jobID in
            if jobID != nil {
                ReviewsWorkspaceView(store: store)
                    .frame(minWidth: 820, minHeight: 540)
            }
        }

        Settings {
            SettingsView(store: store) { enabled in
                palette.setGlobalHotkey(enabled: enabled)
            }
        }
    }
}
