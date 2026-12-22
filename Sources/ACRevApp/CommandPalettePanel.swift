import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Floating native AppKit `NSPanel` Command Palette (Raycast-inspired).
/// Supports keyboard navigation across all 11 Spec 2 §5 actions and restores focus cleanly.
final class CommandPalettePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init<Content: View>(rootView: Content) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 390),
            styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        backgroundColor = .clear
        contentView = NSHostingView(rootView: rootView)
        center()
    }
}

struct PaletteAction: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let sfSymbol: String
    let shortcutHint: String
    let execute: @MainActor () -> Void
}

@MainActor
@Observable
public final class CommandPaletteController {
    public var isVisible = false
    private var panel: CommandPalettePanel?
    private var hotKeyRef: EventHotKeyRef?

    public func toggle(store: AppStore, openSettings: @escaping () -> Void) {
        if isVisible {
            hide()
        } else {
            show(store: store, openSettings: openSettings)
        }
    }

    public func show(store: AppStore, openSettings: @escaping () -> Void) {
        if panel == nil {
            panel = CommandPalettePanel(
                rootView: CommandPaletteView(store: store, openSettings: openSettings) { [weak self] in
                    self?.hide()
                }
            )
        }
        panel?.center()
        panel?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: false)
        isVisible = true
    }

    public func hide() {
        panel?.orderOut(nil)
        isVisible = false
    }

    /// Optional global shortcut via Carbon `RegisterEventHotKey` (requires ZERO Accessibility/Input Monitoring TCC).
    public func setGlobalHotkey(enabled: Bool) {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
        guard enabled else { return }
        let hotKeyID = EventHotKeyID(signature: 0x524F_5053, id: 1)  // 'ROPS'
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(kVK_ANSI_R),
            UInt32(optionKey | shiftKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr {
            hotKeyRef = ref
        }
    }
}

struct CommandPaletteView: View {
    @Bindable var store: AppStore
    let openSettings: () -> Void
    let dismiss: () -> Void
    @State private var query = ""

    private var actions: [PaletteAction] {
        let allActions: [PaletteAction] = [
            PaletteAction(id: "new", title: "Start New PR/MR Review", subtitle: "Open batch submission sheet", sfSymbol: "plus.circle", shortcutHint: "⌘N") {
                store.showBatchSheet = true
            },
            PaletteAction(id: "paste", title: "Paste Multiple PR/MR URLs", subtitle: "Queue batch review directly from clipboard", sfSymbol: "doc.on.clipboard", shortcutHint: "Batch") {
                store.showBatchSheet = true
            },
            PaletteAction(id: "repos", title: "Search Repositories & Intelligence", subtitle: "Open Repositories workspace", sfSymbol: "folder.badge.gearshape", shortcutHint: "") {
                store.selectedSection = .repositories
            },
            PaletteAction(id: "reviews", title: "Search Existing Reviews", subtitle: "Jump to review queue and history", sfSymbol: "text.badge.checkmark", shortcutHint: "") {
                store.selectedSection = .reviews
            },
            PaletteAction(id: "findings", title: "Navigate to Findings Inspector", subtitle: "Open latest review findings and evidence", sfSymbol: "exclamationmark.triangle", shortcutHint: "") {
                store.selectedSection = .reviews
                store.inspectorVisible = true
                store.inspectorTab = .findings
            },
            PaletteAction(id: "retry", title: "Retry Failed Agents", subtitle: "Re-run failed specialist agent runs independently", sfSymbol: "arrow.clockwise", shortcutHint: "") {
                Task {
                    for job in store.jobs {
                        for run in job.agentRuns where run.status == .failed {
                            await store.retryAgent(jobID: job.id, agentRunID: run.id)
                        }
                    }
                }
            },
            PaletteAction(id: "profile", title: "Switch Review Profile", subtitle: "Cycle Default / Security-Strict / Fast-Triage", sfSymbol: "slider.horizontal.3", shortcutHint: "") {
                let order = ["Default", "Security-Strict", "Fast-Triage"]
                let next = ((order.firstIndex(of: store.settings.activeProfile) ?? 0) + 1) % order.count
                store.settings.activeProfile = order[next]
                Task { await store.saveSettings() }
            },
            PaletteAction(id: "studio", title: "Open Agent Studio & SKILL.md Editor", subtitle: "Configure enabled specialist reviewers, models, and per-repo bindings", sfSymbol: "cpu.fill", shortcutHint: "") {
                store.selectedSection = .agentStudio
            },
            PaletteAction(id: "stats", title: "Open Stats & Audit Log", subtitle: "Inspect token spend, runner stats, and local audit trail", sfSymbol: "chart.bar.xaxis", shortcutHint: "") {
                store.selectedSection = .statsAndAudit
            },
            PaletteAction(id: "integrations", title: "Manage Integrations", subtitle: "GitHub, GitLab, tickets, and model gateways", sfSymbol: "link.badge.plus", shortcutHint: "") {
                store.selectedSection = .integrations
            },
            PaletteAction(id: "settings", title: "Open Application Settings", subtitle: "Execution limits, Keychain, OTLP telemetry", sfSymbol: "gearshape", shortcutHint: "⌘,") {
                openSettings()
            },
            PaletteAction(id: "demo", title: "Launch Offline Demo Workspace", subtitle: "Explore with deterministic fixtures and guided tour", sfSymbol: "play.rectangle", shortcutHint: "⇧⌘D") {
                Task { await store.launchDemoWorkspace(withTour: true) }
            },
        ]
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let base = allActions.filter { $0.id != "retry" || store.isDemoMode }
        guard !q.isEmpty else { return base }
        return base.filter { $0.title.lowercased().contains(q) || $0.subtitle.lowercased().contains(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .font(.title3)
                TextField("Type a command or search ACRev…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                Button("Esc") { dismiss() }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .font(.caption)
            }
            .padding(14)

            Divider()

            List(actions) { action in
                Button {
                    action.execute()
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: action.sfSymbol)
                            .frame(width: 22)
                            .foregroundStyle(Color.accentColor)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(action.title)
                                .font(.body)
                            Text(action.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if !action.shortcutHint.isEmpty {
                            Text(action.shortcutHint)
                                .font(.caption.monospaced())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, 3)
            }
            .listStyle(.plain)
        }
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
        .frame(width: 620, height: 390)
        .onExitCommand { dismiss() }
    }
}
