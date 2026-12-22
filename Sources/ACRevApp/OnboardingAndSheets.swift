import ACRevCore
import ACRevIPC
import SwiftUI

// MARK: - Full-Canvas DMG-Style First-Run Onboarding Experience

struct OnboardingView: View {
    @Bindable var store: AppStore
    @State private var step = 0
    @State private var selectedProfile: ReviewProfileKind = .standard
    @State private var selectedProviders: Set<ProviderKind> = [.github, .localGit]
    @State private var selectedAgents: Set<AgentKind> = [.builtInNoShell]
    @State private var enterpriseURL = ""
    @State private var readToken = ""

    private let workspacePresets = [
        "Principal-Workstation",
        "Staff-Platform-Hub",
        "OSS-Maintainer-Lab",
        "Background-Review-Workspace",
    ]

    var body: some View {
        ZStack {
            // Subtle high-end ambient backdrop
            LinearGradient(
                colors: [
                    Color(nsColor: .windowBackgroundColor),
                    Color(red: 0.05, green: 0.14, blue: 0.28).opacity(0.08),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                topStepBar
                    .padding(.horizontal, 36)
                    .padding(.top, 24)
                    .padding(.bottom, 16)

                Divider()

                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        switch step {
                        case 0: welcomeIdentityStep
                        case 1: modeAndAutoDetectorsStep
                        case 2: integrationsStep
                        case 3: discoveryAndAuthStep
                        default: swarmAndPrinciplesStep
                        }
                    }
                    .padding(.horizontal, 44)
                    .padding(.vertical, 28)
                    .frame(maxWidth: 880)
                    .frame(maxWidth: .infinity)
                }

                Divider()

                footerBar
                    .padding(.horizontal, 36)
                    .padding(.vertical, 16)
                    .background(.bar)
            }
        }
    }

    private var topStepBar: some View {
        HStack(spacing: 14) {
            ACRevEmblem(size: 40)
            VStack(alignment: .leading, spacing: 1) {
                ACRevWordmarkText(size: 18, primaryColor: .primary)
                Text("First-Run Principal Setup")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: 8) {
                ForEach(Array(["Identity", "Mode & Detectors", "Integrations", "CLI & Auth", "Starter Fleet"].enumerated()), id: \.offset) { idx, label in
                    HStack(spacing: 5) {
                        Circle()
                            .fill(idx <= step ? Color.accentColor : Color.secondary.opacity(0.25))
                            .frame(width: 8, height: 8)
                        Text(label)
                            .font(.caption.weight(idx == step ? .semibold : .regular))
                            .foregroundStyle(idx == step ? .primary : .secondary)
                    }
                    if idx < 4 {
                        Rectangle()
                            .fill(Color.secondary.opacity(0.2))
                            .frame(width: 14, height: 1)
                    }
                }
            }
            Spacer()
            Button("Skip & Enter Merge Radar") {
                Task { await store.completeOnboarding(startTour: false) }
            }
            .buttonStyle(.borderless)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    // Step 1 — Welcome & Principal Identity
    private var welcomeIdentityStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .center, spacing: 28) {
                VStack(alignment: .leading, spacing: 12) {
                    ACRevWordmarkBanner(height: 108)

                    Text("LOCAL-FIRST · Built for macOS")
                        .font(.caption2.weight(.bold).monospaced())
                        .foregroundStyle(Color.acrevCyan)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.acrevCyan.opacity(0.14), in: Capsule())

                    Text("One skill per agent. One review for you.")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(.white)

                    Text("ACRev selects agents for the files that changed. One checks security, another checks correctness, and a third looks for missing tests. Inspect the evidence before you share feedback.")
                        .font(.subheadline)
                        .foregroundStyle(Color.white.opacity(0.76))
                }
                Spacer()
                ACRevMergeRadarView(
                    activeRoles: [.security, .correctness, .concurrency],
                    failedRoles: [],
                    hasFindingsRoles: [.database]
                )
            }
            .padding(28)
            .heroBannerStyle()

            VStack(alignment: .leading, spacing: 12) {
                Text("1. Name this workstation (Principal Standard)")
                    .font(.headline)
                TextField("e.g. Principal-Workstation", text: $store.settings.workspaceName)
                    .textFieldStyle(.roundedBorder)
                    .font(.title3)
                HStack(spacing: 8) {
                    ForEach(workspacePresets, id: \.self) { preset in
                        Button(preset) {
                            store.settings.workspaceName = preset
                        }
                        .controlSize(.small)
                        .buttonStyle(.bordered)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                Text("2. Default Review Profile")
                    .font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 10)], spacing: 10) {
                    ForEach(ReviewProfileKind.allCases) { profile in
                        Button {
                            selectedProfile = profile
                            store.settings.activeProfile = profile.displayName
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(profile.displayName)
                                        .font(.subheadline.weight(.semibold))
                                    Spacer()
                                    if selectedProfile == profile {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                                Text(profile.summary)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.leading)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                selectedProfile == profile ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.06),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(selectedProfile == profile ? Color.accentColor : Color.secondary.opacity(0.16), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // Step 2 — Workspace Mode (Open Source / Enterprise / Developer) & Auto-Detectors
    private var modeAndAutoDetectorsStep: some View {
        let detectorsBinding = Binding<AutoDetectorConfig>(
            get: { store.settings.effectiveAutoDetectors },
            set: { store.settings.autoDetectors = $0 }
        )
        let preview = RiskAdaptiveSelector.plan(
            forPaths: store.settings.reviewPurpose == .enterprise
                ? ["deploy/k8s/deployment.yaml", "internal/auth/okta_sso.go"]
                : (store.settings.reviewPurpose == .openSource ? ["api/v2/handler.go", "CONTRIBUTING.md"] : ["cmd/cli/session_attach.go", "internal/session/instance.go"]),
            purpose: store.settings.reviewPurpose,
            isFork: store.settings.reviewPurpose == .openSource,
            rawDiff: store.settings.reviewPurpose == .enterprise ? "apiVersion: apps/v1\nkind: Deployment" : "",
            detectors: store.settings.effectiveAutoDetectors,
            customSkills: store.skills
        )
        return VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Operating Mode & Code-Change Auto-Detectors")
                    .font(.title2.weight(.bold))
                Text("Highlight whether you contribute to open source, operate in enterprise engineering, or review local developer diffs — and auto-route both agents and models from each change.")
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                ForEach(WorkspacePurpose.allCases) { purpose in
                    let selected = store.settings.reviewPurpose == purpose
                    Button {
                        store.settings.workspacePurpose = purpose
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: purpose.sfSymbol)
                                    .font(.title3)
                                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                                Spacer()
                                if selected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                            Text(purpose.displayName)
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Text(purpose.tagline)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(selected ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(selected ? Color.accentColor : Color.secondary.opacity(0.18), lineWidth: selected ? 1.5 : 1))
                    }
                    .buttonStyle(.plain)
                }
            }

            GroupBox("Automatic Code-Change Detectors & Model Routing") {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Auto-select specialist agents based on changed code", isOn: $store.settings.riskAdaptiveSelection)
                        .font(.subheadline.weight(.semibold))
                    Toggle("Auto-route model tier (Deep reasoning model for high-risk surfaces & specialists, Fast/Standard model for docs/style)", isOn: detectorsBinding.autoRouteModelsByChange)
                        .font(.subheadline.weight(.semibold))
                    Divider()
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 8) {
                        Toggle("Kubernetes, Helm & IaC manifests", isOn: detectorsBinding.detectKubernetes).toggleStyle(.checkbox).font(.caption)
                        Toggle("Auth, Security, Okta/SSO & Payments", isOn: detectorsBinding.detectSecurityAuth).toggleStyle(.checkbox).font(.caption)
                        Toggle("SQL Queries & Schema Migrations", isOn: detectorsBinding.detectDatabase).toggleStyle(.checkbox).font(.caption)
                        Toggle("API, Protobuf & Route Contracts", isOn: detectorsBinding.detectAPIContracts).toggleStyle(.checkbox).font(.caption)
                        Toggle("Concurrency, Locks & Async Workers", isOn: detectorsBinding.detectConcurrency).toggleStyle(.checkbox).font(.caption)
                        Toggle("Intent & Requirements Drift", isOn: detectorsBinding.detectIntentDrift).toggleStyle(.checkbox).font(.caption)
                        Toggle("Open-Source Forks & Compatibility", isOn: detectorsBinding.detectOpenSourceContributions).toggleStyle(.checkbox).font(.caption)
                        Toggle("Custom Agent SKILL.md Globs", isOn: detectorsBinding.detectCustomSkillGlobs).toggleStyle(.checkbox).font(.caption)
                    }
                }
                .padding(8)
            }

            GroupBox("Live Auto-Route Preview for \(store.settings.reviewPurpose.displayName)") {
                VStack(alignment: .leading, spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(preview.roles) { role in
                                let isDeep = preview.deepRoles.contains(role)
                                HStack(spacing: 4) {
                                    Image(systemName: role.sfSymbol).font(.caption2)
                                    Text(role.displayName).font(.caption2.weight(.semibold))
                                    Text(isDeep ? "DEEP" : "STD")
                                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(isDeep ? .purple : .secondary)
                                }
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Color.accentColor.opacity(0.10), in: Capsule())
                            }
                        }
                    }
                    Text(preview.reasons.joined(separator: " · "))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(6)
            }
        }
    }

    // Step 2 — Integrations & BYOA/BYOM/BYOG
    private var integrationsStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Choose Integrations, Agents & Gateways")
                    .font(.title2.weight(.bold))
                Text("Nothing is required. ACRev stays local-first and only discovers tools you explicitly enable.")
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Git Providers & Requirements")
                    .font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 185), spacing: 10)], spacing: 10) {
                    ForEach([ProviderKind.github, .gitlab, .localGit, .jira, .linear]) { provider in
                        providerCard(provider)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Bring Your Own Agent (BYOA)")
                    .font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 10)], spacing: 10) {
                    ForEach(AgentKind.allCases) { agent in
                        Button {
                            if selectedAgents.contains(agent) {
                                selectedAgents.remove(agent)
                            } else {
                                selectedAgents.insert(agent)
                            }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: selectedAgents.contains(agent) ? "checkmark.square.fill" : "square")
                                    .foregroundStyle(selectedAgents.contains(agent) ? Color.accentColor : .secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(agent.displayName).font(.subheadline.weight(.semibold))
                                    Text(agent == .builtInNoShell ? "Tier 1 · No-Shell Safe" : "Tier 2 · Opt-In CLI")
                                        .font(.caption2)
                                        .foregroundStyle(agent == .builtInNoShell ? .green : .secondary)
                                }
                                Spacer()
                            }
                            .padding(11)
                            .background(selectedAgents.contains(agent) ? Color.accentColor.opacity(0.10) : Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selectedAgents.contains(agent) ? Color.accentColor : Color.secondary.opacity(0.15)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Picker("Default execution runtime", selection: Binding(get: { store.settings.reviewAgentKind }, set: { store.settings.defaultAgentKind = $0 })) {
                    ForEach(AgentKind.allCases.filter { selectedAgents.contains($0) || $0 == .builtInNoShell }) { kind in Text(kind.displayName).tag(kind) }
                }

            VStack(alignment: .leading, spacing: 10) {
                Text("Bring Your Own Model / Gateway (BYOM / BYOG)")
                    .font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 185), spacing: 10)], spacing: 10) {
                    ForEach([ProviderKind.openai, .anthropic, .gemini, .ollama, .litellm, .customGateway]) { provider in
                        providerCard(provider)
                    }
                }
            }
        }
    }

    private func providerCard(_ provider: ProviderKind) -> some View {
        let on = selectedProviders.contains(provider)
        return Button {
            if on { selectedProviders.remove(provider) } else { selectedProviders.insert(provider) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: provider.sfSymbol)
                    .foregroundStyle(on ? Color.accentColor : .secondary)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(provider.displayName).font(.subheadline.weight(.medium))
                    Text(provider == .ollama ? "Local model support" : "Optional")
                        .font(.caption2)
                        .foregroundStyle(provider == .ollama ? .green : .secondary)
                }
                Spacer()
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(on ? Color.accentColor : Color.secondary.opacity(0.4))
            }
            .padding(10)
            .background(on ? Color.accentColor.opacity(0.10) : Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(on ? Color.accentColor : Color.secondary.opacity(0.15)))
        }
        .buttonStyle(.plain)
    }

    // Step 3 — Live Safe CLI & Auth Discovery + Keychain Credentials
    private var discoveryAndAuthStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Safe Local Tool Discovery & Auth Reuse")
                    .font(.title2.weight(.bold))
                Text("Stat-only discovery across PATH, /opt/homebrew/bin, /usr/local/bin, and ~/.local/bin. Never runs shell startup scripts.")
                    .foregroundStyle(.secondary)
            }

            GroupBox("Detected Selected Tools") {
                if store.discoveryResults.isEmpty {
                    HStack {
                        Text("Click 'Scan Selected Tools' to probe installed CLIs and existing auth.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Scan Selected Tools") {
                            Task { await store.discoverSelectedTools(toolsToScan()) }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(8)
                } else {
                    VStack(spacing: 8) {
                        ForEach(store.discoveryResults) { item in
                            HStack {
                                Image(systemName: item.found ? "checkmark.circle.fill" : "minus.circle")
                                    .foregroundStyle(item.found ? .green : .secondary)
                                Text(item.toolName)
                                    .font(.body.monospaced().weight(.semibold))
                                    .frame(width: 90, alignment: .leading)
                                Text(item.found ? (item.version ?? item.resolvedPath ?? "Detected") : "Not installed")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Spacer()
                                if item.authDetected {
                                    Text("Auth Detected")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.orange)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Color.orange.opacity(0.14), in: Capsule())
                                }
                            }
                        }
                    }
                    .padding(6)
                }
            }

            GroupBox("Connect Personal GitHub (Browser OAuth / Token)") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Button("Create GitHub OAuth App ↗") {
                            store.openCreateGitHubOAuthAppInBrowser()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        Button("Generate Token in Browser ↗") {
                            store.openCreateGitHubTokenInBrowser()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        Spacer()
                        Text("You can also sign in via Browser OAuth anytime in Integrations.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    TextField("GitHub / GitLab API URL (leave blank for api.github.com)", text: $enterpriseURL)
                        .textFieldStyle(.roundedBorder)
                    SecureField("Personal Access Token (optional for public OSS PRs; needed for private repos)", text: $readToken)
                        .textFieldStyle(.roundedBorder)
                    if store.settings.reviewPurpose == .enterprise {
                        TextField("Okta / Enterprise OIDC Issuer URL (e.g. https://company.okta.com/oauth2/default)", text: Binding(get: { store.settings.enterpriseSSOIssuer ?? "" }, set: { store.settings.enterpriseSSOIssuer = $0 }))
                            .textFieldStyle(.roundedBorder)
                    }
                }
                .padding(6)
            }

            GroupBox("Optional CLI Companion (`acrev`)") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Install symlink to ~/.local/bin/acrev")
                            .font(.subheadline.weight(.medium))
                        Text(store.cliInstallStatus ?? "Shares the exact same background engine and SQLite state as this app.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Install CLI") {
                        store.installCLISymlink()
                    }
                    .buttonStyle(.bordered)
                }
                .padding(6)
            }
        }
    }

    // Step 5 — 16 Starter Specialists + Unlimited Custom Agents
    private var swarmAndPrinciplesStep: some View {
        let flagshipNew: Set<SpecialistRole> = [.kubernetes, .intent, .blastRadius, .contractVerifier]
        return VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text("16 Starter Specialists — Build Unlimited Custom Agents")
                    .font(.title2.weight(.bold))
                Text("You are never confined to 12 agents. ACRev ships 16 starter specialists (including Kubernetes, Intent, Blast Radius & Logic/Contract Verifier) and lets you create unlimited custom SKILL.md agents in Agent Studio.")
                    .foregroundStyle(.secondary)
            }

            Toggle("Enable Risk-Adaptive Automatic Reviewer & Model Selection", isOn: $store.settings.riskAdaptiveSelection)
                .font(.subheadline.weight(.semibold))

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 205), spacing: 8)], spacing: 8) {
                ForEach(store.availableRoles.isEmpty ? SpecialistRole.starterRoles : store.availableRoles) { role in
                    HStack(spacing: 8) {
                        Image(systemName: role.sfSymbol)
                            .foregroundStyle(flagshipNew.contains(role) ? Color.acrevCyan : Color.accentColor)
                            .frame(width: 18)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 4) {
                                Text(role.displayName).font(.caption.weight(.semibold)).lineLimit(1)
                                if flagshipNew.contains(role) {
                                    Text("NEW")
                                        .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(Color.acrevCyan)
                                        .padding(.horizontal, 4).padding(.vertical, 1)
                                        .background(Color.acrevCyan.opacity(0.16), in: Capsule())
                                }
                            }
                            Text(role.responsibility).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                    }
                    .padding(9)
                    .background(flagshipNew.contains(role) ? Color.acrevCyan.opacity(0.08) : Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                }
            }

            GroupBox("Non-Negotiable Local-First Guarantees") {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 8) {
                    principleRow("No mandatory cloud backend or SaaS")
                    principleRow("No proprietary agent or model lock-in")
                    principleRow("No auto-publication without human approval")
                    principleRow("No plaintext credentials in SQLite or logs")
                    principleRow("Background engine runs with window closed")
                    principleRow("Zero dev tools required for end users")
                }
                .padding(6)
            }
        }
    }

    private func principleRow(_ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark.shield.fill")
                .foregroundStyle(.green)
                .font(.caption)
            Text(text).font(.caption)
        }
    }

    private var footerBar: some View {
        HStack {
            if step > 0 {
                Button("← Back") { step -= 1 }
                    .controlSize(.large)
            } else {
                Button("Explore Offline Demo + Tour") {
                    Task { await store.completeOnboarding(startTour: true) }
                }
                .controlSize(.large)
            }
            Spacer()
            if step < 4 {
                Button(step == 2 ? "Discover Tools & Continue →" : "Continue →") {
                    if step == 2 {
                        Task {
                            await store.discoverSelectedTools(toolsToScan())
                            step = 3
                        }
                    } else {
                        step += 1
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            } else {
                Button("Enter Merge Radar →") {
                    Task {
                        if !readToken.isEmpty && !selectedProviders.contains(.gitlab) {
                            await store.connectPersonalGitHub(
                                token: readToken,
                                baseURL: enterpriseURL.isEmpty ? "https://api.github.com" : enterpriseURL
                            )
                        } else if !readToken.isEmpty || !enterpriseURL.isEmpty {
                            let provider: ProviderKind = selectedProviders.contains(.gitlab) && !selectedProviders.contains(.github) ? .gitlab : .github
                            let cfg = IntegrationConfig(
                                id: "int-onboard-\(provider.rawValue)",
                                provider: provider,
                                instanceName: "\(provider.displayName) Primary",
                                baseURL: enterpriseURL.isEmpty ? (provider.defaultBaseURL ?? "") : enterpriseURL,
                                authMode: "keychain_split",
                                dataTransferConsentAccepted: true
                            )
                            await store.saveIntegration(cfg, readSecret: readToken.isEmpty ? nil : readToken, publishSecret: nil)
                        }
                        await store.completeOnboarding(startTour: false)
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
    }

    private func toolsToScan() -> [String] {
        var tools = ["git"]
        if selectedProviders.contains(.github) { tools.append("gh") }
        if selectedProviders.contains(.gitlab) { tools.append("glab") }
        if selectedAgents.contains(.externalAntigravity) { tools.append("agy") }
        if selectedAgents.contains(.externalCodex) { tools.append("codex") }
        if selectedAgents.contains(.externalClaude) { tools.append("claude") }
        if selectedAgents.contains(.externalGemini) { tools.append("gemini") }
        if selectedAgents.contains(.externalOpenCode) { tools.append("opencode") }
        if selectedProviders.contains(.ollama) { tools.append("ollama") }
        return tools
    }
}

// MARK: - Upgraded Dispatch Agent Swarm Sheet (PR URLs + Local Branch / Staged / Uncommitted)

private enum DispatchReviewMode: String, CaseIterable, Identifiable {
    case auto = "Auto (Risk-Adaptive)"
    case manual = "Manual (Pick Agents)"
    case fast = "Fast (Core Only)"
    case full = "Full (All Enabled Agents)"
    case advisory = "Advisory Only"

    var id: String { rawValue }

    var hint: String {
        switch self {
        case .auto: "Selects relevant specialists from changed file risk and matching custom skills."
        case .manual: "Pick the exact specialist reviewers to run for this batch."
        case .fast: "Runs Correctness, Security, and Code Quality for rapid triage."
        case .full: "Dispatches every enabled reviewer in the local skill library."
        case .advisory: "Non-blocking feedback pass across core domains without gating."
        }
    }

    func resolvedRoles(manualSelection: Set<SpecialistRole>, available: [SpecialistRole]) -> [SpecialistRole] {
        let selected: [SpecialistRole]
        switch self {
        case .auto:
            selected = [.security, .correctness, .reliability, .database, .testing]
        case .manual:
            selected = available.filter { manualSelection.contains($0) }
        case .fast:
            selected = [.correctness, .security, .codeQuality]
        case .full:
            selected = available
        case .advisory:
            selected = [.correctness, .architecture, .documentation, .requirements]
        }
        let result = selected.filter { available.contains($0) }
        return self == .auto && result.isEmpty ? Array(available.prefix(1)) : result
    }
}

struct BatchSubmissionSheet: View {
    @Bindable var store: AppStore
    @State private var inputMode: ReviewInputMode = .prURLs
    @State private var urlsText = ""
    @State private var localBranch = "HEAD"
    @State private var reviewMode: DispatchReviewMode = .auto
    @State private var modelChoice = "auto"
    @State private var workers = 4
    @State private var agentKind: AgentKind = .builtInNoShell
    @State private var selectedRoles: Set<SpecialistRole> = [.security, .correctness, .reliability, .testing]

    private var availableGateways: [IntegrationConfig] { store.integrations.filter { $0.provider.category == .modelGateway && $0.enabled && $0.dataTransferConsentAccepted } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Review pull requests and merge requests").font(.title3.weight(.bold))
                    Text("Paste GitHub PR or GitLab MR URLs — one per line — or review local Git changes.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    if let clip = NSPasteboard.general.string(forType: .string) {
                        inputMode = .prURLs
                        urlsText = clip
                    }
                } label: {
                    Label("Paste Clipboard", systemImage: "doc.on.clipboard")
                }
                .controlSize(.small)
                Button("Load 10-PR Batch") {
                    inputMode = .prURLs
                    urlsText = DemoFixtures.sampleTenPRBatchURLs.joined(separator: "\n")
                }
                .controlSize(.small)
            }

            Picker("Source", selection: $inputMode) {
                ForEach(ReviewInputMode.allCases) { m in
                    Text(m.displayName).tag(m)
                }
            }
            .pickerStyle(.segmented)

            if inputMode == .prURLs {
                TextEditor(text: $urlsText)
                    .font(.caption.monospaced())
                    .frame(height: 130)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.25)))
            } else {
                TextField("Target branch or commitish (e.g. main..HEAD)", text: $localBranch)
                    .textFieldStyle(.roundedBorder)
                Text("Reviews \(inputMode.displayName.lowercased()) in the local repo without sending code externally unless a remote model API is selected.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                Picker("Agent", selection: $agentKind) {
                    ForEach(AgentKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                Picker("Gateway", selection: $modelChoice) {
                    Text("Automatic").tag("auto")
                    Text("Local Ollama").tag("local-ollama")
                    ForEach(availableGateways) { gateway in Text(gateway.instanceName).tag(gateway.id) }
                }
                .frame(width: 210)
                .disabled(agentKind != .builtInNoShell)
                Stepper("Workers: \(workers)", value: $workers, in: 1...12)
                    .frame(width: 130)
            }

            VStack(alignment: .leading, spacing: 6) {
                Picker("Review Mode", selection: $reviewMode) {
                    ForEach(DispatchReviewMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.menu)
                Text(reviewMode.hint)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if reviewMode == .manual {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 6)], spacing: 6) {
                    ForEach(store.availableRoles) { role in
                        Toggle(store.skills.first(where: { $0.id == role.rawValue })?.name ?? role.displayName, isOn: Binding(
                            get: { selectedRoles.contains(role) },
                            set: { on in if on { selectedRoles.insert(role) } else { selectedRoles.remove(role) } }
                        ))
                        .toggleStyle(.checkbox)
                        .font(.caption)
                    }
                }
                .padding(8)
                .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
            }

            Divider()

            HStack {
                Text("Runs in isolated worktrees · Decisions stay on your Mac")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { store.showBatchSheet = false }
                let parsedCount = inputMode == .prURLs
                    ? urlsText.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
                    : 1
                Button("Start review (\(parsedCount))") {
                    let targets = inputMode == .prURLs
                        ? urlsText.split(separator: "\n").map(String.init)
                        : ["local://\(inputMode.rawValue)/\(localBranch)"]
                    let roles = reviewMode.resolvedRoles(manualSelection: selectedRoles, available: store.availableRoles)
                    Task {
                        store.settings.limits.maxConcurrentAgents = max(1, min(16, workers))
                        if agentKind == .builtInNoShell { store.settings.selectedGatewayID = modelChoice == "auto" ? nil : modelChoice }
                        guard await store.saveExecutionSettings() else { return }
                        await store.submitBatch(
                            urls: targets,
                            profile: reviewMode.rawValue,
                            agentKind: agentKind,
                            roles: roles
                        )
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(parsedCount == 0 || reviewMode.resolvedRoles(manualSelection: selectedRoles, available: store.availableRoles).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 680)
        .task {
            agentKind = store.settings.reviewAgentKind
            modelChoice = store.settings.selectedGatewayID ?? "auto"
            workers = max(1, min(12, store.settings.limits.maxConcurrentAgents))
            reviewMode = store.settings.riskAdaptiveSelection ? .auto : .manual
            await store.refreshSkills()
        }
    }
}

// MARK: - Compact Demo-Driven Guided Product Tour Banner

struct GuidedTourBanner: View {
    @Bindable var store: AppStore

    var body: some View {
        let steps = DemoFixtures.guidedTourSteps
        let idx = min(max(0, store.tourStepIndex), steps.count - 1)
        let current = steps[idx]

        HStack(spacing: 14) {
            Image(systemName: "sparkles")
                .foregroundStyle(Color.accentColor)
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text("Guided Tour (\(idx + 1)/\(steps.count)): \(current.title)")
                    .font(.subheadline.weight(.semibold))
                Text(current.body)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if idx > 0 {
                Button("Previous") {
                    store.tourStepIndex -= 1
                    syncSection(for: steps[store.tourStepIndex].section)
                }
                .controlSize(.small)
            }
            if idx + 1 < steps.count {
                Button("Next") {
                    store.tourStepIndex += 1
                    syncSection(for: steps[store.tourStepIndex].section)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            } else {
                Button("Finish Tour") {
                    store.tourActive = false
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            Button {
                store.tourActive = false
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
        }
        .padding(12)
        .background(.regularMaterial)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func syncSection(for key: String) {
        switch key {
        case "commandCenter": store.selectedSection = .commandCenter
        case "reviews": store.selectedSection = .reviews
        case "repositories": store.selectedSection = .repositories
        case "agentStudio": store.selectedSection = .agentStudio
        case "integrations": store.selectedSection = .integrations
        default: break
        }
    }
}
