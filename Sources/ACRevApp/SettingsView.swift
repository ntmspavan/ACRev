import AppKit
import ACRevCore
import ACRevIPC
import SwiftUI

struct SettingsView: View {
    @Bindable var store: AppStore
    let onHotkeyChanged: (Bool) -> Void
    @State private var confirmResetStats = false
    @State private var confirmFactoryReset = false
    @State private var selectedTab = CommandLine.arguments.contains("--runtime-settings") ? "integrations" : "integrations"

    var body: some View {
        TabView(selection: $selectedTab) {
            generalTab
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag("general")
            RuntimeSettingsView(store: store)
                .tabItem { Label("Integrations", systemImage: "point.3.connected.trianglepath.dotted") }
                .tag("integrations")
            AutoDetectorsSettingsView(store: store)
                .tabItem { Label("Auto-Detectors", systemImage: "wand.and.stars") }
                .tag("detectors")
            executionTab
                .tabItem { Label("Execution", systemImage: "gauge.with.dots.needle.67percent") }
                .tag("execution")
            securityTab
                .tabItem { Label("Security", systemImage: "lock.shield") }
                .tag("security")
            telemetryTab
                .tabItem { Label("Telemetry", systemImage: "waveform.path.ecg") }
                .tag("telemetry")
            doctorTab
                .tabItem { Label("Doctor", systemImage: "stethoscope") }
                .tag("doctor")
            resetTab
                .tabItem { Label("Reset", systemImage: "arrow.counterclockwise.circle") }
                .tag("reset")
        }
        .padding(16)
        .frame(width: 920, height: 700)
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
            "Factory Reset ACRev to Brand-New Install?",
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
                ForEach(ReviewProfileKind.allCases) { profile in Text(profile.displayName).tag(profile.displayName) }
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

    private var executionTab: some View {
        Form {
            Stepper("Max Concurrent Reviews: \(store.settings.limits.maxConcurrentReviews)", value: $store.settings.limits.maxConcurrentReviews, in: 1...16)
            Stepper("Max Concurrent Agents: \(store.settings.limits.maxConcurrentAgents)", value: $store.settings.limits.maxConcurrentAgents, in: 1...32)
            Stepper("Memory Watchdog Limit: \(store.settings.limits.memoryLimitMB) MB", value: $store.settings.limits.memoryLimitMB, in: 512...16384, step: 256)
            Stepper("Worktree Disk Quota: \(store.settings.limits.diskQuotaGB) GB", value: $store.settings.limits.diskQuotaGB, in: 2...200)
            Stepper("Worktree Retention: \(store.settings.limits.worktreeRetentionHours) hrs", value: $store.settings.limits.worktreeRetentionHours, in: 1...720)
            Stepper("Daily Cost Budget: $\(Int(store.settings.limits.dailyCostBudgetUSD))", value: $store.settings.limits.dailyCostBudgetUSD, in: 1...500, step: 5)
            Toggle("Prevent system sleep ONLY while review jobs are active", isOn: $store.settings.limits.preventSleepWhileActive)
            Text("The background service runs within your signed-in macOS user session. Adjust resource limits for your workload.")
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
            Text("Approved comments are saved on this Mac. Share them manually after checking the code and removing any sensitive details.")
                .font(.caption)
                .foregroundStyle(.secondary)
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
                        Text("Removes all saved Keychain credentials, integrations, repositories, bare Git mirrors, detached worktrees, review history, and preferences — returning ACRev to its exact first-launch state.")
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

// MARK: - Dedicated Mode & Auto-Detectors Setup Tab

struct AutoDetectorsSettingsView: View {
    @Bindable var store: AppStore
    @State private var samplePaths = "deploy/k8s/deployment.yaml, internal/auth/session.go"
    @State private var simulateFork = false
    @State private var savedBanner: String?

    private var detectorsBinding: Binding<AutoDetectorConfig> {
        Binding(
            get: { store.settings.effectiveAutoDetectors },
            set: { store.settings.autoDetectors = $0 }
        )
    }

    private var simulatedPaths: [String] {
        samplePaths.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    private var simulatedPlan: RiskAdaptiveSelector.AutoRoutePlan {
        RiskAdaptiveSelector.plan(
            forPaths: simulatedPaths,
            purpose: store.settings.reviewPurpose,
            isFork: simulateFork,
            rawDiff: samplePaths.contains("yaml") || samplePaths.contains("k8s") ? "apiVersion: apps/v1\nkind: Deployment" : "",
            detectors: store.settings.effectiveAutoDetectors,
            customSkills: store.skills
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Workspace Mode & Code-Change Auto-Detectors")
                            .font(.title2.weight(.semibold))
                        Text("Configure Open Source, Enterprise, or Developer defaults and auto-route both specialist agents and model tiers from every diff.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Save Auto-Detectors") {
                        Task {
                            if await store.saveExecutionSettings() {
                                savedBanner = "Saved mode (\(store.settings.reviewPurpose.displayName)) & auto-detectors."
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }

                if let savedBanner {
                    Label(savedBanner, systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                }

                // 1. Highlighted 3-Mode Selector
                GroupBox("1. Operating Mode (Open Source · Enterprise · Developer)") {
                    HStack(spacing: 10) {
                        ForEach(WorkspacePurpose.allCases) { purpose in
                            let selected = store.settings.reviewPurpose == purpose
                            Button {
                                store.settings.workspacePurpose = purpose
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Image(systemName: purpose.sfSymbol)
                                            .foregroundStyle(selected ? Color.accentColor : .secondary)
                                        Text(purpose.displayName)
                                            .font(.subheadline.weight(.semibold))
                                        Spacer()
                                        if selected {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundStyle(Color.accentColor)
                                        }
                                    }
                                    Text(purpose.tagline)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                .background(selected ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? Color.accentColor : Color.secondary.opacity(0.16), lineWidth: selected ? 1.5 : 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(6)
                }

                // 2. Toggleable Auto-Detectors & Model Auto-Routing
                GroupBox("2. Automatic Code-Change Detectors & Model Routing") {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("Enable Risk-Adaptive Auto-Selection of Specialists", isOn: $store.settings.riskAdaptiveSelection)
                            .font(.subheadline.weight(.semibold))
                        Toggle("Auto-Route Model Tier by Code Change (Deep model for high-risk specialists & diffs, Fast/Standard model for docs/style)", isOn: detectorsBinding.autoRouteModelsByChange)
                            .font(.subheadline.weight(.semibold))
                        Divider()
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 10) {
                            detectorToggle("Kubernetes, Helm & IaC", detail: "Routes Kubernetes, Blast Radius, Security & Reliability", isOn: detectorsBinding.detectKubernetes)
                            detectorToggle("Auth, Security, Okta & Payments", detail: "Routes Security, Correctness, Testing & Blast Radius", isOn: detectorsBinding.detectSecurityAuth)
                            detectorToggle("Database Queries & Migrations", detail: "Routes Database, Reliability, Performance & Logic/Contract", isOn: detectorsBinding.detectDatabase)
                            detectorToggle("API, Protobuf & Route Contracts", detail: "Routes API Compatibility, Logic/Contract & Blast Radius", isOn: detectorsBinding.detectAPIContracts)
                            detectorToggle("Concurrency, Locks & Workers", detail: "Routes Concurrency, Performance, Reliability & Logic/Contract", isOn: detectorsBinding.detectConcurrency)
                            detectorToggle("Intent & Requirements Drift", detail: "Routes Intent & Requirements against PR title & diff", isOn: detectorsBinding.detectIntentDrift)
                            detectorToggle("Open-Source Fork & Conventions", detail: "Detects external fork PRs, API compat & regression tests", isOn: detectorsBinding.detectOpenSourceContributions)
                            detectorToggle("Custom Agent SKILL.md Globs", detail: "Auto-triggers your custom Agent Studio skills by file glob", isOn: detectorsBinding.detectCustomSkillGlobs)
                        }
                    }
                    .padding(6)
                }

                // 3. Live Auto-Routing Simulator
                GroupBox("3. Live Agent & Model Auto-Router Preview") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 6) {
                            Text("Try a change:").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            presetButton("K8s + RBAC") {
                                samplePaths = "deploy/k8s/deployment.yaml, deploy/k8s/rbac.yaml"
                                simulateFork = false
                            }
                            presetButton("Auth / Session CLI") {
                                samplePaths = "cmd/agent-deck/session_cmd.go, internal/session/instance.go"
                                simulateFork = false
                            }
                            presetButton("SQL Payment Migration") {
                                samplePaths = "migrations/014_refund_ledger.sql, services/payment/worker.py"
                                simulateFork = false
                            }
                            presetButton("OSS Fork PR") {
                                samplePaths = "api/v2/handler.go, README.md"
                                simulateFork = true
                            }
                            presetButton("Docs Only") {
                                samplePaths = "README.md, docs/INSTALL_AND_UPGRADE.md"
                                simulateFork = false
                            }
                        }

                        HStack {
                            TextField("Simulated changed file paths (comma-separated)", text: $samplePaths)
                                .textFieldStyle(.roundedBorder)
                                .font(.caption.monospaced())
                            Toggle("Fork PR", isOn: $simulateFork)
                                .toggleStyle(.checkbox)
                                .font(.caption)
                        }

                        let plan = simulatedPlan
                        HStack(spacing: 6) {
                            Text("Auto-Selected (\(plan.roles.count)):").font(.caption.weight(.semibold))
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(plan.roles) { role in
                                        let isDeep = plan.deepRoles.contains(role)
                                        HStack(spacing: 4) {
                                            Image(systemName: role.sfSymbol).font(.caption2)
                                            Text(role.displayName).font(.caption2.weight(.semibold))
                                            Text(isDeep ? "DEEP" : "STD")
                                                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                                .foregroundStyle(isDeep ? .purple : .secondary)
                                                .padding(.horizontal, 4).padding(.vertical, 1)
                                                .background((isDeep ? Color.purple : Color.secondary).opacity(0.14), in: Capsule())
                                        }
                                        .padding(.horizontal, 8).padding(.vertical, 4)
                                        .background(Color.accentColor.opacity(0.10), in: Capsule())
                                    }
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(plan.reasons, id: \.self) { reason in
                                Label(reason, systemImage: "arrow.turn.down.right")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(6)
                }
            }
            .padding(8)
        }
    }

    private func detectorToggle(_ title: String, detail: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption.weight(.semibold))
                Text(detail).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .toggleStyle(.checkbox)
    }

    private func presetButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.bordered)
            .controlSize(.mini)
    }
}

/// The same live execution settings are used by desktop, CLI and external triggers.
struct RuntimeSettingsView: View {
    @Bindable var store: AppStore
    @State private var editingIntegration: IntegrationConfig?
    @State private var showAddIntegration = false
    @State private var discovering = false
    @State private var testingAll = false

    private let tools = ["git", "gh", "glab", "codex", "claude", "gemini", "opencode", "agy", "ollama", "node"]
    private var gateways: [IntegrationConfig] { store.integrations.filter { $0.provider.category == .modelGateway && $0.enabled && $0.dataTransferConsentAccepted } }

    private var activeRuntimeSummary: String {
        if store.settings.reviewAgentKind == .builtInNoShell {
            if let gwID = store.settings.selectedGatewayID {
                if gwID == "local-ollama" { return "Local Ollama" }
                if let gw = gateways.first(where: { $0.id == gwID }) { return gw.instanceName }
            }
            return store.localOllamaModels.isEmpty ? "Built-In Native (Auto)" : "Local Ollama (\(store.localOllamaModels.first ?? ""))"
        }
        return store.settings.reviewAgentKind.displayName
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Current Integrations, Live Status & On-Demand Tests").font(.title2.weight(.semibold))
                        Text("Inspect Claude Code, Codex, Gemini CLI, OpenCode, Antigravity, Custom CLIs, GitHub, Okta SSO, Ollama & Gateways — test, update, or switch anytime.").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    HStack(spacing: 8) {
                        Button {
                            Task {
                                discovering = true
                                await store.discoverSelectedTools(tools)
                                await store.refreshAll()
                                discovering = false
                            }
                        } label: {
                            Label(discovering ? "Scanning…" : "Refresh Detection", systemImage: "arrow.clockwise")
                        }
                        .disabled(discovering || testingAll)

                        Button {
                            Task { await runAllOnDemandTests() }
                        } label: {
                            Label(testingAll ? "Testing All…" : "Test All Active", systemImage: "checkmark.shield")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(testingAll || discovering)
                    }
                }

                // Active Stack Overview Strip
                GroupBox("Active Stack Summary") {
                    HStack(spacing: 14) {
                        statusChip(label: "MODE", value: store.settings.reviewPurpose.shortBadge, tint: .blue)
                        statusChip(label: "ACTIVE RUNTIME", value: activeRuntimeSummary, tint: .green)
                        statusChip(label: "GITHUB", value: store.connectedGitHubUser.map { "@\($0.login)" } ?? "Public API", tint: store.connectedGitHubUser != nil ? .green : .cyan)
                        statusChip(label: "OKTA / SSO", value: (store.settings.enterpriseSSOIssuer ?? "").isEmpty ? "Not set" : "Configured", tint: (store.settings.enterpriseSSOIssuer ?? "").isEmpty ? .secondary : .orange)
                        statusChip(label: "SKILLS", value: "\(store.availableRoles.count) enabled", tint: .purple)
                        Spacer()
                        Button("+ Add Integration") { showAddIntegration = true }
                            .controlSize(.small)
                    }
                    .padding(4)
                }

                GroupBox("Default Runtime & Model Routing") {
                    VStack(alignment: .leading, spacing: 9) {
                        Picker("Workspace mode", selection: Binding(get: { store.settings.reviewPurpose }, set: { store.settings.workspacePurpose = $0 })) {
                            ForEach(WorkspacePurpose.allCases) { purpose in Text(purpose.displayName).tag(purpose) }
                        }
                        Toggle("Auto-select specialists & route model tiers from changed code", isOn: $store.settings.riskAdaptiveSelection)
                        Picker("Default execution runtime", selection: Binding(get: { store.settings.reviewAgentKind }, set: { store.settings.defaultAgentKind = $0 })) {
                            ForEach(AgentKind.allCases) { kind in Text(kind.displayName).tag(kind) }
                        }
                        Picker("Model gateway when using native runtime", selection: Binding(get: { store.settings.selectedGatewayID ?? "auto" }, set: { store.settings.selectedGatewayID = $0 == "auto" ? nil : $0 })) {
                            Text("Automatic configured gateway / local Ollama").tag("auto")
                            Text("Local Ollama").tag("local-ollama")
                            ForEach(gateways) { gateway in Text(gateway.instanceName).tag(gateway.id) }
                        }
                        HStack {
                            Text("16 starter specialists + unlimited custom folders in Agent Studio").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button("Apply & Save") { Task { await store.saveExecutionSettings() } }.buttonStyle(.borderedProminent)
                        }
                    }.padding(5)
                }

                GroupBox("Open Agent CLIs & Custom CLI Adapters") {
                    VStack(alignment: .leading, spacing: 11) {
                        ForEach(AgentKind.allCases.filter { $0 != .builtInNoShell }) { kind in
                            runtimeRow(kind)
                            Divider()
                        }
                        HStack {
                            Text("Node.js runtime").font(.subheadline.weight(.semibold))
                            TextField("Auto-detect Node.js (used by Gemini CLI / Codex)", text: Binding(get: { store.settings.manualToolOverrides["node"] ?? "" }, set: { store.settings.manualToolOverrides["node"] = $0 }))
                                .font(.caption.monospaced())
                            Button("Choose…") { chooseExecutable(tool: "node") }
                        }
                        Text("Test Review runs a real 2-line synthetic review fixture with the selected CLI and validates structured JSON output without touching private repos.").font(.caption).foregroundStyle(.secondary)
                    }.padding(5)
                }

                GroupBox("Git Providers, Enterprise Hosts & Okta / OIDC SSO") {
                    VStack(alignment: .leading, spacing: 10) {
                        endpointRow(title: "Public GitHub API (Open Source Mode)", key: "public-github", detail: "Anonymous public PR metadata & diffs without credentials")
                        ForEach(store.integrations.filter { $0.provider.category != .modelGateway }) { integration in
                            Divider()
                            integrationRow(integration)
                        }
                        Divider()
                        HStack {
                            TextField("Okta / Enterprise HTTPS OIDC Issuer (e.g. https://company.okta.com/oauth2/default)", text: Binding(get: { store.settings.enterpriseSSOIssuer ?? "" }, set: { store.settings.enterpriseSSOIssuer = $0 }))
                                .font(.caption.monospaced())
                            Button("Save Issuer") { Task { await store.saveExecutionSettings() } }
                                .controlSize(.small)
                        }
                        endpointRow(title: "Okta / Enterprise SSO Discovery", key: "enterprise-sso", detail: "Verifies /.well-known/openid-configuration. Organization SSO approval uses your browser sign-in flow.")
                        HStack {
                            Button("Manage GitHub OAuth & Accounts") { store.selectedSection = .integrations }
                            Button("+ Add GitHub / GitLab / Jira / Linear") { showAddIntegration = true }
                        }
                    }.padding(5)
                }

                GroupBox("Model APIs, Local Ollama & Custom Gateways") {
                    VStack(alignment: .leading, spacing: 11) {
                        let ollamaActive = store.settings.reviewAgentKind == .builtInNoShell && (store.settings.selectedGatewayID == "local-ollama" || (store.settings.selectedGatewayID == nil && gateways.filter { $0.provider != .ollama }.isEmpty))
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text("Local Ollama (127.0.0.1:11434)").font(.subheadline.weight(.semibold))
                                    if ollamaActive {
                                        Text("ACTIVE").font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(.green)
                                            .padding(.horizontal, 6).padding(.vertical, 1).background(Color.green.opacity(0.14), in: Capsule())
                                    }
                                }
                                Text(store.localOllamaModels.isEmpty ? "No reachable models detected — start Ollama" : "\(store.localOllamaModels.count) model(s): \(store.localOllamaModels.joined(separator: " · "))").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                checkLabel(store.settings.runtimeChecks?["gateway:local-ollama"])
                            }
                            Spacer()
                            Button("Use") {
                                store.settings.defaultAgentKind = .builtInNoShell
                                store.settings.selectedGatewayID = "local-ollama"
                                Task { await store.saveExecutionSettings() }
                            }
                            runtimeTestButton(RuntimeTestParam(agentKind: .builtInNoShell, gatewayID: "local-ollama"))
                        }
                        ForEach(store.integrations.filter { $0.provider.category == .modelGateway }) { integration in
                            Divider()
                            integrationRow(integration)
                        }
                        Text("Configure a standard model and deeper model per gateway. High-risk specialists (Security, Correctness, Concurrency, Database, Kubernetes, Intent, Blast Radius, Logic & Contract) automatically route to the deeper model.").font(.caption).foregroundStyle(.secondary)
                        Button("+ Add Cloud Model / LiteLLM / Custom Gateway") { showAddIntegration = true }
                    }.padding(5)
                }
            }.padding(8)
        }
        .sheet(item: $editingIntegration) { integration in
            IntegrationSettingsEdit(store: store, integration: integration)
        }
        .sheet(isPresented: $showAddIntegration) {
            AddIntegrationQuickSheet(store: store)
        }
        .task(id: store.isConnected) {
            if store.discoveryResults.isEmpty && store.isConnected {
                discovering = true
                await store.discoverSelectedTools(tools)
                discovering = false
            }
        }
    }

    private func runAllOnDemandTests() async {
        testingAll = true
        defer { testingAll = false }
        await store.discoverSelectedTools(tools)
        await store.testProviderEndpoint(key: "public-github")
        if let issuer = store.settings.enterpriseSSOIssuer?.trimmingCharacters(in: .whitespacesAndNewlines), !issuer.isEmpty {
            await store.testProviderEndpoint(key: "enterprise-sso")
        }
        for integration in store.integrations where integration.enabled {
            await store.testIntegration(id: integration.id)
        }
        if store.settings.reviewAgentKind == .builtInNoShell {
            await store.testRuntime(RuntimeTestParam(agentKind: .builtInNoShell, gatewayID: store.settings.selectedGatewayID ?? "local-ollama"))
        } else {
            await store.testRuntime(RuntimeTestParam(agentKind: store.settings.reviewAgentKind))
        }
    }

    private func statusChip(label: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: 8, weight: .bold, design: .monospaced)).foregroundStyle(.secondary)
            Text(value).font(.caption.weight(.semibold)).foregroundStyle(tint).lineLimit(1)
        }
        .padding(.horizontal, 9).padding(.vertical, 5)
        .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
    }

    private func runtimeRow(_ kind: AgentKind) -> some View {
        let tool = kind.cliTool ?? "custom"
        let candidate = kind.cliTool != nil ? store.discoveryResults.first { $0.toolName == tool } : nil
        let isDefault = store.settings.reviewAgentKind == kind
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(kind.displayName).font(.subheadline.weight(.semibold))
                        if isDefault {
                            Text("ACTIVE")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundStyle(.green)
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background(Color.green.opacity(0.14), in: Capsule())
                        }
                        if candidate?.authDetected == true {
                            Text("AUTH DETECTED")
                                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background(Color.orange.opacity(0.14), in: Capsule())
                        }
                    }
                    if kind == .externalCustom {
                        let path = store.settings.manualToolOverrides["custom"] ?? ""
                        Text(path.isEmpty ? "Configure any executable that accepts a review prompt and outputs ACRev JSON" : "Executable: \(path)")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text(candidate.map { $0.found ? ($0.compatible ? "Installed · \($0.version ?? "version detected") · \($0.resolvedPath ?? "")" : "Installed · version check failed (\($0.securityNote ?? ""))") : "CLI not detected on PATH or standard locations" } ?? "Discovery pending")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    checkLabel(store.settings.runtimeChecks?[kind.rawValue])
                }
                Spacer()
                Button(isDefault ? "Selected" : "Use") {
                    store.settings.defaultAgentKind = kind
                    Task { await store.saveExecutionSettings() }
                }
                .disabled(isDefault)
                runtimeTestButton(RuntimeTestParam(agentKind: kind))
                if kind != .externalCustom {
                    Link("Install / Update", destination: installerURL(kind)).font(.caption)
                }
            }
            HStack {
                TextField(candidate?.resolvedPath ?? (kind == .externalCustom ? "Path to custom review CLI executable" : "Auto-detect CLI executable"), text: Binding(get: { store.settings.manualToolOverrides[tool] ?? "" }, set: { store.settings.manualToolOverrides[tool] = $0 }))
                    .font(.caption.monospaced())
                Button("Choose…") { chooseExecutable(tool: tool) }
            }
            HStack {
                TextField("Model override (optional)", text: Binding(get: { store.settings.runtimeModelOverrides?[kind.rawValue] ?? "" }, set: { value in
                    var models = store.settings.runtimeModelOverrides ?? [:]
                    models[kind.rawValue] = value
                    store.settings.runtimeModelOverrides = models
                })).font(.caption.monospaced())
                if kind == .externalOpenCode && !store.localOllamaModels.isEmpty {
                    Menu("Choose Local Model") {
                        ForEach(store.localOllamaModels, id: \.self) { model in
                            Button(model) {
                                var models = store.settings.runtimeModelOverrides ?? [:]
                                models[kind.rawValue] = "ollama/\(model)"
                                store.settings.runtimeModelOverrides = models
                            }
                        }
                    }
                }
                Button("Update") { Task { await store.saveExecutionSettings() } }
                    .controlSize(.small)
            }
        }
    }

    private func installerURL(_ kind: AgentKind) -> URL {
        let urls: [AgentKind: String] = [
            .externalCodex: "https://developers.openai.com/codex/cli",
            .externalClaude: "https://code.claude.com/docs/en/setup",
            .externalGemini: "https://geminicli.com/docs/get-started/installation/",
            .externalOpenCode: "https://opencode.ai/docs/",
            .externalAntigravity: "https://antigravity.google/docs/getting-started/",
        ]
        return URL(string: urls[kind] ?? "https://ollama.com/download")!
    }

    private func chooseExecutable(tool: String) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            store.settings.manualToolOverrides[tool] = url.path
            Task { await store.saveExecutionSettings() }
        }
    }

    private func runtimeTestButton(_ request: RuntimeTestParam) -> some View {
        Button(store.runtimeTestsInProgress.contains(request.key) ? "Testing…" : "Test Review") { Task { await store.testRuntime(request) } }
            .disabled(store.runtimeTestsInProgress.contains(request.key))
    }

    private func endpointRow(title: String, key: String, detail: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
                checkLabel(store.settings.runtimeChecks?[key])
            }
            Spacer()
            Button(store.runtimeTestsInProgress.contains(key) ? "Testing…" : "Test Connection") { Task { await store.testProviderEndpoint(key: key) } }.disabled(store.runtimeTestsInProgress.contains(key))
        }
    }

    private func integrationRow(_ integration: IntegrationConfig) -> some View {
        let isActiveGateway = integration.provider.category == .modelGateway
            && store.settings.reviewAgentKind == .builtInNoShell
            && store.settings.selectedGatewayID == integration.id
        return HStack {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(integration.instanceName).font(.subheadline.weight(.semibold))
                    if isActiveGateway {
                        Text("ACTIVE").font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(.green)
                            .padding(.horizontal, 6).padding(.vertical, 1).background(Color.green.opacity(0.14), in: Capsule())
                    }
                }
                Text("\(integration.provider.displayName) · \(integration.enabled ? "Enabled" : "Disabled") · \(integration.baseURL)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if let status = integration.lastTestStatus, let date = integration.lastTestAt, let ok = integration.lastTestOK { checkLabel(RuntimeCheckResult(ok: ok, message: status, testedAt: date)) }
                else { Text("Connection test pending").font(.caption).foregroundStyle(.secondary) }
                if integration.provider.category == .modelGateway { checkLabel(store.settings.runtimeChecks?["gateway:\(integration.id)"]) }
            }
            Spacer()
            if integration.provider.category == .modelGateway {
                Button(isActiveGateway ? "Selected" : "Use") {
                    store.settings.defaultAgentKind = .builtInNoShell
                    store.settings.selectedGatewayID = integration.id
                    Task { await store.saveExecutionSettings() }
                }
                .disabled(isActiveGateway || !integration.enabled || !integration.dataTransferConsentAccepted)
            }
            Button("Edit") { editingIntegration = integration }
            Button("Test Connection") { Task { await store.testIntegration(id: integration.id) } }
            if integration.provider.category == .modelGateway {
                runtimeTestButton(RuntimeTestParam(agentKind: .builtInNoShell, gatewayID: integration.id))
            }
        }
    }

    @ViewBuilder private func checkLabel(_ result: RuntimeCheckResult?) -> some View {
        if let result {
            HStack(alignment: .top, spacing: 4) {
                Image(systemName: result.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(result.ok ? Color.green : Color.orange)
                VStack(alignment: .leading, spacing: 1) {
                    Text(result.message).font(.caption).textSelection(.enabled)
                    Text("Tested \(result.testedAt.formatted(date: .omitted, time: .shortened))").font(.caption2).foregroundStyle(.secondary)
                }
            }
        } else { Text("Live test pending").font(.caption).foregroundStyle(.secondary) }
    }
}

private struct IntegrationSettingsEdit: View {
    @Bindable var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State var integration: IntegrationConfig
    @State private var secret = ""

    var body: some View {
        Form {
            TextField("Name", text: $integration.instanceName)
            TextField("API endpoint", text: $integration.baseURL)
            SecureField("Replace read credential (optional)", text: $secret)
            if integration.provider.category == .modelGateway {
                TextField("Standard model ID", text: Binding(get: { integration.modelName ?? "" }, set: { integration.modelName = $0 }))
                TextField("Deeper model ID (optional — auto-routed for high-risk roles)", text: Binding(get: { integration.deepModelName ?? "" }, set: { integration.deepModelName = $0 }))
            }
            Toggle("Enabled", isOn: $integration.enabled)
            Toggle("Allow data transfers to this endpoint", isOn: $integration.dataTransferConsentAccepted)
            HStack {
                Button("Cancel") { dismiss() }
                Spacer()
                Button("Save Integration") { Task { if await store.saveIntegration(integration, readSecret: secret.isEmpty ? nil : secret, publishSecret: nil) { dismiss() } } }.buttonStyle(.borderedProminent)
            }
        }.padding(18).frame(width: 500)
    }
}

private struct AddIntegrationQuickSheet: View {
    @Bindable var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var provider: ProviderKind = .litellm
    @State private var instanceName = ""
    @State private var baseURL = ProviderKind.litellm.defaultBaseURL ?? ""
    @State private var readSecret = ""
    @State private var standardModel = ""
    @State private var deepModel = ""
    @State private var consent = false

    var body: some View {
        Form {
            Picker("Provider / Gateway", selection: $provider) {
                ForEach(ProviderKind.allCases) { p in Text(p.displayName).tag(p) }
            }
            .onChange(of: provider) { _, p in baseURL = p.defaultBaseURL ?? "" }
            TextField("Instance Name (e.g. Corp LiteLLM, GitHub Enterprise)", text: $instanceName)
            TextField("Base URL", text: $baseURL)
            SecureField("API Key / Token (stored in Keychain)", text: $readSecret)
            if provider.category == .modelGateway {
                TextField("Standard Model ID (optional)", text: $standardModel)
                TextField("Deeper Model ID (optional — auto-routed on high-risk diffs)", text: $deepModel)
            }
            Text(provider.dataTransferDisclosure).font(.caption).foregroundStyle(.secondary)
            Toggle("I understand and approve data transfers to this endpoint", isOn: $consent)
            HStack {
                Button("Cancel") { dismiss() }
                Spacer()
                Button("Save Integration") {
                    let cfg = IntegrationConfig(
                        id: "int-\(UUID().uuidString.prefix(8).lowercased())",
                        provider: provider,
                        instanceName: instanceName.isEmpty ? provider.displayName : instanceName,
                        baseURL: baseURL,
                        authMode: "keychain_split",
                        dataTransferConsentAccepted: consent,
                        modelName: standardModel.isEmpty ? nil : standardModel,
                        deepModelName: deepModel.isEmpty ? nil : deepModel
                    )
                    Task {
                        if await store.saveIntegration(cfg, readSecret: readSecret.isEmpty ? nil : readSecret, publishSecret: nil) {
                            dismiss()
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!consent)
            }
        }
        .padding(18)
        .frame(width: 520)
    }
}
