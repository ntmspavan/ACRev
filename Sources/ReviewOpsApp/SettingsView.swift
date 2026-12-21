import ReviewOpsIPC
import SwiftUI

struct SettingsView: View {
    @Bindable var store: AppStore
    let onHotkeyChanged: (Bool) -> Void
    @State private var confirmResetStats = false
    @State private var confirmFactoryReset = false

    var body: some View {
        TabView {
            generalTab
                .tabItem { Label("General", systemImage: "gearshape") }
            macMiniTab
                .tabItem { Label("Mac Mini", systemImage: "desktopcomputer") }
            securityTab
                .tabItem { Label("Security", systemImage: "lock.shield") }
            telemetryTab
                .tabItem { Label("Telemetry", systemImage: "waveform.path.ecg") }
            doctorTab
                .tabItem { Label("Doctor", systemImage: "stethoscope") }
            resetTab
                .tabItem { Label("Reset", systemImage: "arrow.counterclockwise.circle") }
        }
        .padding(16)
        .frame(width: 620, height: 440)
        .confirmationDialog(
            "Reset PR History & Cost Stats?",
            isPresented: $confirmResetStats,
            titleVisibility: .visible
        ) {
            Button("Reset Stats & History", role: .destructive) {
                Task { await store.resetStatsAndReviews() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Clears all review jobs, findings, diffs, and cost/run counters ($0.00). Your GitHub connection, Keychain tokens, repositories, and custom skills remain untouched.")
        }
        .confirmationDialog(
            "Factory Reset ReviewOPS to Brand-New Install?",
            isPresented: $confirmFactoryReset,
            titleVisibility: .visible
        ) {
            Button("Erase Everything & Start Fresh", role: .destructive) {
                Task { await store.factoryResetApp() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Wipes all Keychain credentials, integrations, repositories, cached Git mirrors/worktrees, PR history, cost stats, and settings, then restarts First-Run Onboarding as a brand-new installation.")
        }
    }

    private var generalTab: some View {
        Form {
            Toggle("Launch background review service at login (SMAppService)", isOn: $store.settings.limits.launchAtLogin)
            Toggle("Enable privacy-safe native notifications", isOn: $store.settings.limits.notificationsEnabled)
            Toggle("Enable global Command Palette shortcut (Option+Shift+R)", isOn: $store.settings.limits.globalHotkeyEnabled)
                .onChange(of: store.settings.limits.globalHotkeyEnabled) { _, val in
                    onHotkeyChanged(val)
                }
            Text("Uses Carbon RegisterEventHotKey — zero Accessibility or Input Monitoring permissions required.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Picker("Default Review Profile", selection: $store.settings.activeProfile) {
                Text("Default").tag("Default")
                Text("Security-Strict").tag("Security-Strict")
                Text("Fast-Triage").tag("Fast-Triage")
            }
            HStack {
                Spacer()
                Button("Save General Settings") {
                    Task { await store.saveSettings() }
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private var macMiniTab: some View {
        Form {
            Stepper("Max Concurrent Reviews: \(store.settings.limits.maxConcurrentReviews)", value: $store.settings.limits.maxConcurrentReviews, in: 1...16)
            Stepper("Max Concurrent Agents: \(store.settings.limits.maxConcurrentAgents)", value: $store.settings.limits.maxConcurrentAgents, in: 1...32)
            Stepper("Memory Watchdog Limit: \(store.settings.limits.memoryLimitMB) MB", value: $store.settings.limits.memoryLimitMB, in: 512...16384, step: 256)
            Stepper("Worktree Disk Quota: \(store.settings.limits.diskQuotaGB) GB", value: $store.settings.limits.diskQuotaGB, in: 2...200)
            Stepper("Worktree Retention: \(store.settings.limits.worktreeRetentionHours) hrs", value: $store.settings.limits.worktreeRetentionHours, in: 1...720)
            Stepper("Daily Cost Budget: $\(Int(store.settings.limits.dailyCostBudgetUSD))", value: $store.settings.limits.dailyCostBudgetUSD, in: 1...500, step: 5)
            Toggle("Prevent system sleep ONLY while review jobs are active", isOn: $store.settings.limits.preventSleepWhileActive)
            Text("Note: SMAppService LaunchAgents require Automatic Login for unattended reboot recovery on Mac Mini (incompatible with FileVault).")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Save Limits") {
                    Task { await store.saveSettings() }
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private var securityTab: some View {
        Form {
            LabeledContent("Integrity Status", value: store.serviceStatus.integrityStatus)
            LabeledContent("Credential Store", value: store.isDemoMode ? "Isolated Demo (no secrets)" : "Engine-Owned Keychain / Dev Store")
            Toggle("Allow Opt-In Unattended Publish (per-repo allowlist still required)", isOn: $store.settings.limits.unattendedPublishEnabled)
            Stepper("Max Auto Comments / PR: \(store.settings.limits.maxAutoCommentsPerPR)", value: $store.settings.limits.maxAutoCommentsPerPR, in: 1...50)
            Text("Guardrails: Default reviewer has NO shell access. Unattended publish blocks forks/drafts, strips ```suggestion blocks and external images, neutralizes @mentions, scans for secrets, and reconciles idempotency markers before retry.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Save Security Settings") {
                    Task { await store.saveSettings() }
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private var telemetryTab: some View {
        Form {
            Toggle("Enable External OpenTelemetry (OTLP/HTTP) Export", isOn: $store.settings.telemetry.enabled)
            TextField("OTLP Endpoint URL", text: $store.settings.telemetry.endpointURL)
            TextField("Service Name", text: $store.settings.telemetry.serviceName)
            Toggle("Strict Attribute Allowlist & Redaction (Recommended)", isOn: $store.settings.telemetry.redactSensitiveAttributes)
            Text("Use an OTLP/HTTP URL ending in /v1/traces. Logs go to /v1/logs. Turning off telemetry stops exports. Git hosts and configured agents may still use the network.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Button("Test OTLP Ping") {
                    Task { await store.testTelemetry() }
                }
                Spacer()
                Button("Save Telemetry Settings") {
                    Task { await store.saveSettings() }
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private var doctorTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Local Environment Diagnostics").font(.headline)
                Spacer()
                Button("Run Doctor") {
                    Task { await store.runDoctor() }
                }
                .buttonStyle(.borderedProminent)
            }
            if let report = store.doctorReport {
                List(report.checks) { check in
                    HStack {
                        Image(systemName: check.passed ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(check.passed ? .green : .red)
                        VStack(alignment: .leading) {
                            Text(check.name).font(.subheadline.weight(.semibold))
                            Text(check.summary).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                ContentUnavailableView("Run Diagnostics", systemImage: "stethoscope", description: Text("Checks system compatibility, SQLite WAL, IPC socket length, Git CLI, and OTLP status."))
            }
        }
    }

    private var resetTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            GroupBox("Reset Review History & Cost Statistics") {
                HStack(alignment: .center, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Clear PRs, Findings & Cost Counters")
                            .font(.subheadline.weight(.semibold))
                        Text("Resets PR review history, findings, diffs, specialist run counts, and fleet spend back to $0.00. Keeps your connected GitHub account, Keychain tokens, repos, and custom skills.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Reset Stats & PRs", role: .destructive) {
                        confirmResetStats = true
                    }
                    .buttonStyle(.bordered)
                }
                .padding(8)
            }

            GroupBox("Factory Reset (Fresh Brand-New Installation)") {
                HStack(alignment: .center, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Erase All Local Data & Restart Onboarding")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.red)
                        Text("Removes all saved Keychain credentials, integrations, repositories, bare Git mirrors, detached worktrees, review history, and preferences — returning ReviewOPS to its exact first-launch state.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Factory Reset…", role: .destructive) {
                        confirmFactoryReset = true
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                }
                .padding(8)
            }
            Spacer()
        }
    }
}
