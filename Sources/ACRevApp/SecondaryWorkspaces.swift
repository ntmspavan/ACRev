import AppKit
import ACRevIPC
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Repositories & Intelligence Workspace

private enum RepoSortOption: String, CaseIterable, Identifiable {
    case recentlyUpdated = "Recent"
    case nameAZ = "Name A–Z"
    case mostWorktrees = "Worktrees"
    case diskUsage = "Disk Size"

    var id: String { rawValue }
}

private enum PRSortOption: String, CaseIterable, Identifiable {
    case recentlyUpdated = "Recent"
    case newestNumber = "Newest #"
    case oldestNumber = "Oldest #"

    var id: String { rawValue }
}

struct RepositoriesWorkspaceView: View {
    @Bindable var store: AppStore
    @State private var selectedRepoID: String?
    @State private var isDropTargeted = false
    @State private var loadingPRsForRepo: String?

    // Repo search, filter & sort
    @State private var repoSearch = ""
    @State private var repoProviderFilter: String = "all"
    @State private var repoSort: RepoSortOption = .recentlyUpdated

    // Open PRs collapsible & large-list controls (100+ PR friendly!)
    @State private var prSectionCollapsed = false
    @State private var prSearch = ""
    @State private var prHideDrafts = false
    @State private var prSort: PRSortOption = .recentlyUpdated
    @State private var showAllPRs = false
    private let defaultPRPreviewLimit = 10

    private var filteredRepos: [RepositoryRecord] {
        let q = repoSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matches = store.repositories.filter { repo in
            if repoProviderFilter != "all" && repo.provider.rawValue != repoProviderFilter {
                return false
            }
            guard !q.isEmpty else { return true }
            return repo.name.lowercased().contains(q) || repo.remoteURL.lowercased().contains(q)
        }
        switch repoSort {
        case .recentlyUpdated:
            return matches.sorted { ($0.lastSyncedAt ?? .distantPast) > ($1.lastSyncedAt ?? .distantPast) }
        case .nameAZ:
            return matches.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .mostWorktrees:
            return matches.sorted { ($0.activeWorktrees, $0.name) > ($1.activeWorktrees, $1.name) }
        case .diskUsage:
            return matches.sorted { $0.diskUsageBytes > $1.diskUsageBytes }
        }
    }

    private var selectedRepo: RepositoryRecord? {
        filteredRepos.first(where: { $0.id == selectedRepoID }) ?? filteredRepos.first
    }

    private func filteredPRs(for repoName: String) -> [GitHubPullRequestSummary] {
        let all = store.githubPRsByRepo[repoName] ?? []
        let q = prSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = all.filter { pr in
            if prHideDrafts && pr.isDraft { return false }
            guard !q.isEmpty else { return true }
            return pr.title.lowercased().contains(q)
                || pr.userLogin.lowercased().contains(q)
                || pr.headRef.lowercased().contains(q)
                || String(pr.number).contains(q)
        }
        switch prSort {
        case .recentlyUpdated:
            return filtered.sorted { ($0.updatedAt ?? .distantPast) > ($1.updatedAt ?? .distantPast) }
        case .newestNumber:
            return filtered.sorted { $0.number > $1.number }
        case .oldestNumber:
            return filtered.sorted { $0.number < $1.number }
        }
    }

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                // Repo Search, Provider Filter & Sort Bar
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass").font(.caption).foregroundStyle(.secondary)
                        TextField("Filter repos…", text: $repoSearch)
                            .textFieldStyle(.plain)
                            .font(.caption)
                        if !repoSearch.isEmpty {
                            Button { repoSearch = "" } label: {
                                Image(systemName: "xmark.circle.fill").font(.caption2).foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))

                    HStack(spacing: 6) {
                        Picker("Provider", selection: $repoProviderFilter) {
                            Text("All (\(store.repositories.count))").tag("all")
                            Text("GitHub").tag(ProviderKind.github.rawValue)
                            Text("GitLab").tag(ProviderKind.gitlab.rawValue)
                            Text("Local").tag(ProviderKind.localGit.rawValue)
                        }
                        .pickerStyle(.menu)
                        .controlSize(.small)
                        .labelsHidden()

                        Picker("Sort", selection: $repoSort) {
                            ForEach(RepoSortOption.allCases) { opt in
                                Text(opt.rawValue).tag(opt)
                            }
                        }
                        .pickerStyle(.menu)
                        .controlSize(.small)
                        .labelsHidden()
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 10)
                .padding(.bottom, 6)

                VStack(spacing: 4) {
                    Image(systemName: "arrow.down.doc")
                        .font(.caption)
                        .foregroundStyle(isDropTargeted ? Color.accentColor : .secondary)
                    Text("Drop a local Git repo folder here")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(8)
                .background(isDropTargeted ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.06))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4])).foregroundStyle(isDropTargeted ? Color.accentColor : Color.secondary.opacity(0.3)))
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
                .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                    guard let provider = providers.first else { return false }
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in
                        guard let url else { return }
                        Task { @MainActor in await store.addLocalRepository(url: url) }
                    }
                    return true
                }

                Divider()

                List(filteredRepos, selection: $selectedRepoID) { repo in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(repo.name).font(.subheadline.weight(.semibold).monospaced()).lineLimit(1)
                            Spacer()
                            if let prCount = store.githubPRsByRepo[repo.name]?.count, prCount > 0 {
                                Text("\(prCount) PRs")
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .foregroundStyle(Color.acrevCyan)
                                    .padding(.horizontal, 5).padding(.vertical, 1)
                                    .background(Color.acrevCyan.opacity(0.14), in: Capsule())
                            }
                        }
                        HStack(spacing: 6) {
                            Text(repo.provider.displayName).font(.caption2).foregroundStyle(.secondary)
                            Text("• \(repo.activeWorktrees) wt").font(.caption2).foregroundStyle(.secondary)
                            if repo.diskUsageBytes > 0 {
                                Text("• \(ByteCountFormatter.string(fromByteCount: repo.diskUsageBytes, countStyle: .file))").font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let synced = repo.lastSyncedAt {
                                Text(store.relativeTimeString(from: synced))
                                    .font(.system(size: 9.5).monospacedDigit())
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .padding(.vertical, 3)
                    .tag(repo.id)
                }
                .listStyle(.inset)
            }
            .frame(minWidth: 270, idealWidth: 315, maxWidth: 400, maxHeight: .infinity, alignment: .top)

            ScrollView {
                if let repo = selectedRepo {
                    let intel = store.repoIntelligenceByID[repo.id]
                    VStack(alignment: .leading, spacing: 16) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(repo.name).font(.title2.weight(.bold).monospaced())
                                Text(repo.remoteURL).font(.caption.monospaced()).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if store.connectedGitHubUser != nil {
                                Button("Sync GitHub") { Task { await store.refreshGitHubRepos() } }
                            } else {
                                Button("Connect GitHub") { store.selectedSection = .integrations }
                            }
                            Button("Sync & Re-Index") { Task { await store.syncRepositories(repoID: repo.id) } }
                            Button("Prune Worktrees") { Task { await store.pruneWorktrees() } }
                        }

                        if repo.provider == .github && repo.name.contains("/") && !repo.name.hasPrefix("acme/") {
                            let allPRs = store.githubPRsByRepo[repo.name] ?? []
                            let visiblePRs = filteredPRs(for: repo.name)
                            let displayedPRs = showAllPRs ? visiblePRs : Array(visiblePRs.prefix(defaultPRPreviewLimit))

                            GroupBox {
                                VStack(alignment: .leading, spacing: 10) {
                                    // Header with 1-Click Collapse / Shrink Toggle!
                                    HStack(spacing: 8) {
                                        Button {
                                            withAnimation(.easeInOut(duration: 0.16)) {
                                                prSectionCollapsed.toggle()
                                            }
                                        } label: {
                                            HStack(spacing: 6) {
                                                Image(systemName: prSectionCollapsed ? "chevron.right" : "chevron.down")
                                                    .font(.caption.weight(.bold))
                                                    .foregroundStyle(.secondary)
                                                    .frame(width: 12)
                                                Label("Open Pull Requests", systemImage: "arrow.triangle.pull")
                                                    .font(.headline)
                                                if !allPRs.isEmpty {
                                                    Text("\(allPRs.count)")
                                                        .font(.caption2.weight(.bold).monospacedDigit())
                                                        .foregroundStyle(Color.acrevCyan)
                                                        .padding(.horizontal, 7).padding(.vertical, 2)
                                                        .background(Color.acrevCyan.opacity(0.14), in: Capsule())
                                                }
                                            }
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)

                                        Spacer()

                                        if loadingPRsForRepo == repo.name {
                                            ProgressView().controlSize(.small)
                                        }
                                        Button(prSectionCollapsed ? "Expand" : "Shrink") {
                                            withAnimation(.easeInOut(duration: 0.16)) {
                                                prSectionCollapsed.toggle()
                                            }
                                        }
                                        .controlSize(.small)
                                        Button("Refresh PRs") {
                                            loadingPRsForRepo = repo.name
                                            Task {
                                                await store.loadGitHubPRs(ownerRepo: repo.name)
                                                loadingPRsForRepo = nil
                                            }
                                        }
                                        .controlSize(.small)
                                    }

                                    if !prSectionCollapsed {
                                        if store.connectedGitHubUser == nil {
                                            Text("Connect your personal GitHub in Integrations to fetch live open PRs, clone isolated worktrees, and run live reviews.")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        } else if loadingPRsForRepo == repo.name && allPRs.isEmpty {
                                            Text("Fetching up to 100 open pull requests from GitHub for \(repo.name)…")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        } else if store.githubPRsByRepo[repo.name] != nil {
                                            // Inline PR Search, Draft Filter & Sort Bar (for repos with 100+ PRs)
                                            if allPRs.count > 3 {
                                                HStack(spacing: 8) {
                                                    HStack(spacing: 5) {
                                                        Image(systemName: "magnifyingglass").font(.caption2).foregroundStyle(.secondary)
                                                        TextField("Filter PRs by #num, title, @author, branch…", text: $prSearch)
                                                            .textFieldStyle(.plain)
                                                            .font(.caption)
                                                        if !prSearch.isEmpty {
                                                            Button { prSearch = "" } label: {
                                                                Image(systemName: "xmark.circle.fill").font(.caption2).foregroundStyle(.secondary)
                                                            }
                                                            .buttonStyle(.plain)
                                                        }
                                                    }
                                                    .padding(.horizontal, 8).padding(.vertical, 4)
                                                    .background(Color.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 6))

                                                    Toggle("Hide Drafts", isOn: $prHideDrafts)
                                                        .toggleStyle(.checkbox)
                                                        .controlSize(.small)
                                                        .font(.caption)

                                                    Picker("Sort", selection: $prSort) {
                                                        ForEach(PRSortOption.allCases) { s in
                                                            Text(s.rawValue).tag(s)
                                                        }
                                                    }
                                                    .pickerStyle(.menu)
                                                    .controlSize(.small)
                                                    .labelsHidden()
                                                    .frame(width: 110)
                                                }
                                            }

                                            if visiblePRs.isEmpty {
                                                Text(allPRs.isEmpty ? "No open pull requests found for \(repo.name)." : "No open PRs match your filter.")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            } else {
                                                ForEach(displayedPRs) { pr in
                                                    HStack(spacing: 10) {
                                                        VStack(alignment: .leading, spacing: 2) {
                                                            HStack(spacing: 6) {
                                                                Text("#\(String(pr.number))")
                                                                    .font(.caption.weight(.bold).monospaced())
                                                                    .foregroundStyle(Color.acrevCyan)
                                                                Text(pr.title)
                                                                    .font(.subheadline.weight(.medium))
                                                                    .lineLimit(1)
                                                                if pr.isDraft {
                                                                    Text("DRAFT")
                                                                        .font(.system(size: 8.5, weight: .bold))
                                                                        .padding(.horizontal, 5).padding(.vertical, 1)
                                                                        .background(Color.secondary.opacity(0.16), in: Capsule())
                                                                }
                                                            }
                                                            HStack(spacing: 6) {
                                                                Text("@\(pr.userLogin) · \(pr.headRef) → \(pr.baseRef) · \(pr.headSHA.prefix(7))")
                                                                    .font(.caption2.monospaced())
                                                                    .foregroundStyle(.secondary)
                                                                if let upd = pr.updatedAt {
                                                                    Text("· \(store.relativeTimeString(from: upd))")
                                                                        .font(.caption2.monospacedDigit())
                                                                        .foregroundStyle(.tertiary)
                                                                }
                                                            }
                                                        }
                                                        Spacer()
                                                        Button("Review PR") {
                                                            Task { await store.reviewGitHubPR(pr: pr) }
                                                        }
                                                        .buttonStyle(.borderedProminent)
                                                        .controlSize(.small)
                                                    }
                                                    .padding(.vertical, 3)
                                                    if pr.id != displayedPRs.last?.id { Divider() }
                                                }

                                                // Expand / Shrink pagination bar when > 10 PRs exist
                                                if visiblePRs.count > defaultPRPreviewLimit {
                                                    HStack {
                                                        Text("Showing \(displayedPRs.count) of \(visiblePRs.count) open PRs")
                                                            .font(.caption2)
                                                            .foregroundStyle(.secondary)
                                                        Spacer()
                                                        Button(showAllPRs ? "Shrink to Top \(defaultPRPreviewLimit)" : "Show All \(visiblePRs.count) PRs") {
                                                            withAnimation(.easeInOut(duration: 0.16)) {
                                                                showAllPRs.toggle()
                                                            }
                                                        }
                                                        .controlSize(.small)
                                                    }
                                                    .padding(.top, 4)
                                                }
                                            }
                                        } else {
                                            Text("Select Refresh PRs to fetch open pull requests for \(repo.name).")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    } else {
                                        Text("List collapsed (\(allPRs.count) open PR(s)) — click Expand or the chevron to browse.")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(6)
                            }
                        }

                        // Dynamic Repo Context & SKILL.md / AGENTS.md Generator
                        GroupBox("Dynamic Repo Context (`AGENTS.md`, `SKILL.md` & `guardrails.md`)") {
                            let generated = store.generatedContextByRepo[repo.id]
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    if let generated {
                                        HStack(spacing: 8) {
                                            Text("Stack: \(generated.detectedStack.joined(separator: ", "))")
                                                .font(.caption.weight(.semibold))
                                            Text("AGENTS.md: \(generated.hasAgentsMD ? "Present" : "Missing")")
                                                .font(.caption2.monospaced())
                                                .foregroundStyle(generated.hasAgentsMD ? .green : .orange)
                                            Text("SKILL.md: \(generated.hasSkillMD ? "Present" : "Missing")")
                                                .font(.caption2.monospaced())
                                                .foregroundStyle(generated.hasSkillMD ? .green : .orange)
                                        }
                                    } else {
                                        Text("Inspect this repo's stack & structure to auto-generate tailored AGENTS.md and SKILL.md context.")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button("Generate Dynamic Context") {
                                        Task { await store.generateRepoContext(repo: repo) }
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                                }

                                if let generated {
                                    Text("Source: \(generated.sourceSummary)")
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                    HStack(spacing: 8) {
                                        Button("Save AGENTS.md to Local Repo…") {
                                            let content = store.repoContextMarkdown[repo.id] ?? generated.agentsMarkdown
                                            if FileManager.default.fileExists(atPath: repo.remoteURL) {
                                                Task { await store.writeContextFileToLocalRepo(directoryPath: repo.remoteURL, relativeFilePath: "AGENTS.md", content: content) }
                                            } else {
                                                store.pickDirectoryAndSaveContextFile(relativeFilePath: "AGENTS.md", content: content)
                                            }
                                        }
                                        .controlSize(.small)
                                        Button("Save .acrev/SKILL.md to Local Repo…") {
                                            let content = store.repoSkillMarkdown[repo.id] ?? generated.skillMarkdown
                                            if FileManager.default.fileExists(atPath: repo.remoteURL) {
                                                Task { await store.writeContextFileToLocalRepo(directoryPath: repo.remoteURL, relativeFilePath: ".acrev/SKILL.md", content: content) }
                                            } else {
                                                store.pickDirectoryAndSaveContextFile(relativeFilePath: ".acrev/SKILL.md", content: content)
                                            }
                                        }
                                        .controlSize(.small)
                                        Button("Edit in Agent Studio →") {
                                            store.selectedSection = .agentStudio
                                        }
                                        .buttonStyle(.borderless)
                                        .font(.caption)
                                    }
                                }
                            }
                            .padding(6)
                        }

                        GroupBox("Repository Intelligence (Git-Native, SQLite-Persisted)") {
                            VStack(alignment: .leading, spacing: 8) {
                                LabeledContent("Default Branch", value: intel?.defaultBranch ?? repo.defaultBranch)
                                LabeledContent("CODEOWNERS", value: intel?.hasCodeowners == true ? (intel?.codeownersSummary ?? "Present") : "Not found")
                                LabeledContent("PR/MR Template", value: intel?.prTemplatePath ?? "None")
                                LabeledContent("Agent Instruction Files", value: (intel?.agentInstructionFiles ?? []).isEmpty ? "None" : intel!.agentInstructionFiles.joined(separator: ", "))
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(6)
                        }

                        if let langs = intel?.languageBreakdown, !langs.isEmpty {
                            GroupBox("Language Breakdown") {
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110))], spacing: 8) {
                                    ForEach(langs.sorted(by: { $0.value > $1.value }), id: \.key) { lang, count in
                                        HStack {
                                            Text(lang.capitalized).font(.caption.weight(.medium))
                                            Spacer()
                                            Text("\(count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                        }
                                        .padding(6)
                                        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                                    }
                                }
                                .padding(4)
                            }
                        }

                        if let hotspots = intel?.hotspots, !hotspots.isEmpty {
                            GroupBox("Recent Churn Hotspots") {
                                VStack(alignment: .leading, spacing: 6) {
                                    ForEach(hotspots, id: \.path) { spot in
                                        HStack {
                                            Text(spot.path).font(.caption.monospaced())
                                            Spacer()
                                            Text("\(spot.commitCount) commits").font(.caption2).foregroundStyle(.secondary)
                                        }
                                    }
                                }
                                .padding(4)
                            }
                        }
                    }
                    .padding(20)
                } else {
                    ContentUnavailableView("No Repositories Connected", systemImage: "folder.badge.plus")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Repositories")
        .task(id: selectedRepo?.id) {
            prSearch = ""
            showAllPRs = false
            guard let repo = selectedRepo,
                  repo.provider == .github,
                  repo.name.contains("/"),
                  !repo.name.hasPrefix("acme/"),
                  store.connectedGitHubUser != nil else { return }
            if store.githubPRsByRepo[repo.name] == nil {
                loadingPRsForRepo = repo.name
                await store.loadGitHubPRs(ownerRepo: repo.name)
                loadingPRsForRepo = nil
            }
        }
    }
}

// MARK: - Agent Studio (12 Specialists + SKILL.md Editor + Per-Repo Matrix)

struct AgentStudioView: View {
    @Bindable var store: AppStore
    @State private var studioTab = 0
    @State private var selectedReviewerID: String? = "security"
    @State private var draftSkill: SkillPack?
    @State private var draftGlobs = "*"
    @State private var selectedRepoID: String?
    @State private var selectedSharedPackID: String? = "pack-security-baseline"

    // New Skill Sheet State
    @State private var showNewSkillSheet = false
    @State private var skillName = ""
    @State private var skillDesc = ""
    @State private var skillGlobs = "**/*.go, **/*.swift, **/*.ts"
    @State private var skillSeverity: FindingSeverity = .high
    @State private var skillBody = """
    # Custom Specialist Skill

    ## Check
    1. Verify error propagation and boundary inputs on every modified function.
    2. Ensure no secrets, tokens, or PII leak into logs or error responses.
    3. Confirm regression test coverage exists for changed control flow.
    """

    // New Shared Context Pack Sheet State
    @State private var showNewPackSheet = false
    @State private var packName = ""
    @State private var packDesc = ""
    @State private var packMarkdown = "# Shared Context Pack\n- Document cross-repository invariants, APIs, and shared guardrails here."

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Agent Studio — 16 Starter Specialists + Unlimited Custom Agents")
                        .font(.title3.weight(.bold))
                    Text("Start from 16 built-in roles (including Kubernetes, Intent, Blast Radius & Logic/Contract Verifier) and build unlimited folder-based SKILL.md agents.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button { store.openSkillsDirectory() } label: { Label("Skills Folder", systemImage: "folder") }
                    .controlSize(.small)
                Button { Task { await store.refreshSkills(); loadDraft() } } label: { Label("Reload", systemImage: "arrow.clockwise") }
                    .controlSize(.small)
                Button("+ New Skill") { showNewSkillSheet = true }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                Picker("Tab", selection: $studioTab) {
                    Text("Specialists").tag(0)
                    Text("Per-Repo Context").tag(1)
                    Text("Skills Library").tag(2)
                    Text("Shared Packs").tag(3)
                }
                .pickerStyle(.segmented)
                .frame(width: 440)
            }
            .padding(16)
            .background(.bar)

            Divider()

            switch studioTab {
            case 0: specialistEditorPane
            case 1: perRepoContextPane
            case 2: skillsLibraryPane
            default: sharedContextPacksPane
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Agent Studio")
        .task { await store.refreshSkills(); loadDraft() }
        .onChange(of: selectedReviewerID) { _, _ in loadDraft() }
        .sheet(isPresented: $showNewSkillSheet) {
            newSkillSheet
        }
        .sheet(isPresented: $showNewPackSheet) {
            newSharedPackSheet
        }
    }

    private func loadDraft() {
        draftSkill = store.skills.first { $0.id == selectedReviewerID } ?? store.skills.first
        draftGlobs = draftSkill?.fileGlobs.joined(separator: ", ") ?? "*"
    }

    private var specialistEditorPane: some View {
        HSplitView {
            List(store.skills, selection: $selectedReviewerID) { skill in
                let role = SpecialistRole(rawValue: skill.id)
                let isStarter = SpecialistRole.starterRoles.contains(role)
                HStack(spacing: 8) {
                    Circle().fill(skill.enabled ? Color.green : Color.secondary).frame(width: 7, height: 7)
                    Image(systemName: role.sfSymbol)
                        .font(.caption).foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text(skill.name).font(.caption.weight(.semibold)).lineLimit(1)
                            Text(isStarter ? "STARTER" : "CUSTOM")
                                .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(isStarter ? .secondary : Color.acrevCyan)
                                .padding(.horizontal, 4).padding(.vertical, 1)
                                .background((isStarter ? Color.secondary : Color.acrevCyan).opacity(0.14), in: Capsule())
                        }
                        Text(skill.id).font(.caption2.monospaced()).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 3)
                .tag(skill.id)
            }
            .listStyle(.inset)
            .frame(minWidth: 220, idealWidth: 260, maxWidth: 320)

            if let draft = Binding($draftSkill) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(draft.wrappedValue.name).font(.title2.weight(.bold))
                                Text("skills/\(draft.wrappedValue.id)/SKILL.md").font(.caption.monospaced()).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Save SKILL.md") {
                                var updated = draft.wrappedValue
                                updated.fileGlobs = draftGlobs.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                                Task {
                                    if await store.saveSkillPack(updated) { loadDraft() }
                                }
                            }.buttonStyle(.borderedProminent)
                        }

                        GroupBox("Reviewer configuration") {
                            VStack(alignment: .leading, spacing: 10) {
                                TextField("Name", text: draft.name)
                                TextField("Description", text: draft.description)
                                TextField("File globs (comma-separated)", text: $draftGlobs)
                                HStack {
                                    Toggle("Enabled", isOn: draft.enabled)
                                    Spacer()
                                    Picker("Severity", selection: draft.defaultSeverity) {
                                        ForEach(FindingSeverity.allCases, id: \.self) { severity in
                                            Text(severity.displayName).tag(severity)
                                        }
                                    }
                                }
                                Text("Select the agent runtime when submitting a review. Auto mode adds matching enabled custom reviewers.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }.padding(8)
                        }

                        GroupBox("Review instructions") {
                            TextEditor(text: Binding(
                                get: { draft.wrappedValue.bodyMarkdown ?? "" },
                                set: { draft.wrappedValue.bodyMarkdown = $0 }
                            ))
                            .font(.system(size: 12, design: .monospaced))
                            .frame(minHeight: 240)
                            .padding(4)
                        }

                        if !store.skillIssues.isEmpty {
                            GroupBox("Skills requiring attention") {
                                ForEach(store.skillIssues, id: \.self) { issue in
                                    Label(issue, systemImage: "exclamationmark.triangle")
                                        .font(.caption).foregroundStyle(.orange)
                                }
                            }
                        }
                    }
                    .padding(20)
                }
            } else {
                ContentUnavailableView("No reviewer skills", systemImage: "folder.badge.plus", description: Text("Open the skills folder or add a new SKILL.md."))
            }
        }
    }

    private var perRepoContextPane: some View {
        HSplitView {
            List(store.repositories, selection: $selectedRepoID) { repo in
                VStack(alignment: .leading, spacing: 2) {
                    Text(repo.name).font(.caption.weight(.semibold).monospaced())
                    let count = store.repoBoundRoles[repo.id]?.count ?? 0
                    Text("\(count) bound specialist(s)").font(.caption2).foregroundStyle(.secondary)
                }
                .tag(repo.id)
            }
            .listStyle(.inset)
            .frame(minWidth: 220, idealWidth: 260, maxWidth: 320)

            if let repo = store.repositories.first(where: { $0.id == selectedRepoID }) ?? store.repositories.first {
                let generated = store.generatedContextByRepo[repo.id]
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(repo.name).font(.title2.weight(.bold).monospaced())
                                if let generated {
                                    Text("Stack: \(generated.detectedStack.joined(separator: ", ")) · AGENTS.md: \(generated.hasAgentsMD ? "Present" : "Missing") · SKILL.md: \(generated.hasSkillMD ? "Present" : "Missing")")
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button("Generate Dynamic Context") {
                                Task { await store.generateRepoContext(repo: repo) }
                            }
                            .buttonStyle(.bordered)
                            Button("Save Repo Profile") {
                                store.bannerMessage = "Saved per-repo specialist bindings, SKILL.md, AGENTS.md & guardrails for \(repo.name)."
                            }
                            .buttonStyle(.borderedProminent)
                        }

                        GroupBox("1. Bound Specialist Agents") {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 8)], spacing: 8) {
                                ForEach(store.availableRoles) { role in
                                    let bound = store.repoBoundRoles[repo.id]?.contains(role) ?? false
                                    Toggle(isOn: Binding(
                                        get: { bound },
                                        set: { on in
                                            var set = store.repoBoundRoles[repo.id] ?? []
                                            if on { set.insert(role) } else { set.remove(role) }
                                            store.repoBoundRoles[repo.id] = set
                                        }
                                    )) {
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(role.displayName).font(.caption.weight(.semibold))
                                            Text(role.responsibility).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                        }
                                    }
                                    .toggleStyle(.checkbox)
                                }
                            }
                            .padding(6)
                        }

                        GroupBox("2. Attach Shared Context Packs (Multi-Repo)") {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(Array(store.sharedContextPacks.enumerated()), id: \.element.id) { idx, pack in
                                    let attached = pack.repoIDs.contains(repo.id)
                                    Toggle(isOn: Binding(
                                        get: { attached },
                                        set: { on in
                                            if on && !store.sharedContextPacks[idx].repoIDs.contains(repo.id) {
                                                store.sharedContextPacks[idx].repoIDs.append(repo.id)
                                            } else if !on {
                                                store.sharedContextPacks[idx].repoIDs.removeAll { $0 == repo.id }
                                            }
                                        }
                                    )) {
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(pack.name).font(.caption.weight(.semibold))
                                            Text(pack.description).font(.caption2).foregroundStyle(.secondary)
                                        }
                                    }
                                    .toggleStyle(.checkbox)
                                }
                            }
                            .padding(6)
                        }

                        GroupBox {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("3. Dynamic Repo SKILL.md (Repo-Specific Checklist)").font(.subheadline.weight(.semibold))
                                    Spacer()
                                    Button("Save .acrev/SKILL.md to Local Repo…") {
                                        let content = store.repoSkillMarkdown[repo.id] ?? generated?.skillMarkdown ?? "# SKILL.md — \(repo.name)\n"
                                        if FileManager.default.fileExists(atPath: repo.remoteURL) {
                                            Task { await store.writeContextFileToLocalRepo(directoryPath: repo.remoteURL, relativeFilePath: ".acrev/SKILL.md", content: content) }
                                        } else {
                                            store.pickDirectoryAndSaveContextFile(relativeFilePath: ".acrev/SKILL.md", content: content)
                                        }
                                    }
                                    .controlSize(.small)
                                }
                                TextEditor(text: Binding(
                                    get: { store.repoSkillMarkdown[repo.id] ?? generated?.skillMarkdown ?? "# SKILL.md — \(repo.name)\nClick 'Generate Dynamic Context' above to auto-build a checklist from this repo's stack." },
                                    set: { store.repoSkillMarkdown[repo.id] = $0 }
                                ))
                                .font(.system(size: 12, design: .monospaced))
                                .frame(height: 135)
                            }
                        }

                        GroupBox {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("4. Repo Context (`AGENTS.md` / `context.md`)").font(.subheadline.weight(.semibold))
                                    Spacer()
                                    Button("Save AGENTS.md to Local Repo…") {
                                        let content = store.repoContextMarkdown[repo.id] ?? generated?.agentsMarkdown ?? "# AGENTS.md — \(repo.name)\n"
                                        if FileManager.default.fileExists(atPath: repo.remoteURL) {
                                            Task { await store.writeContextFileToLocalRepo(directoryPath: repo.remoteURL, relativeFilePath: "AGENTS.md", content: content) }
                                        } else {
                                            store.pickDirectoryAndSaveContextFile(relativeFilePath: "AGENTS.md", content: content)
                                        }
                                    }
                                    .controlSize(.small)
                                }
                                TextEditor(text: Binding(
                                    get: { store.repoContextMarkdown[repo.id] ?? generated?.agentsMarkdown ?? "# AGENTS.md — \(repo.name)\nClick 'Generate Dynamic Context' to populate from live repo structure." },
                                    set: { store.repoContextMarkdown[repo.id] = $0 }
                                ))
                                .font(.system(size: 12, design: .monospaced))
                                .frame(height: 145)
                            }
                        }

                        GroupBox("5. Repo Guardrails (guardrails.md — hard block rules)") {
                            TextEditor(text: Binding(
                                get: { store.repoGuardrailsMarkdown[repo.id] ?? generated?.guardrailsMarkdown ?? "# Hard guardrails\n- Never weaken HMAC/auth checks.\n- Require parameterized SQL queries." },
                                set: { store.repoGuardrailsMarkdown[repo.id] = $0 }
                            ))
                            .font(.system(size: 12, design: .monospaced))
                            .frame(height: 105)
                        }
                    }
                    .padding(20)
                }
            }
        }
    }

    private var skillsLibraryPane: some View {
        VStack(spacing: 0) {
            HStack {
                Text("\(store.skills.count) skill folders · data-only Markdown")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("+ Create New Skill") { showNewSkillSheet = true }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            Divider()

            List(store.skills) { skill in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: "doc.plaintext.fill").foregroundStyle(.teal)
                        Text(skill.name).font(.headline)
                        Text(skill.defaultSeverity.displayName.uppercased())
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.14), in: Capsule())
                        Spacer()
                        Button("Edit") { selectedReviewerID = skill.id; loadDraft(); studioTab = 0 }
                            .controlSize(.mini)
                        if !SpecialistRole.starterRoles.contains(SpecialistRole(rawValue: skill.id)) {
                            Button("Delete", role: .destructive) {
                                Task { await store.deleteSkillPack(id: skill.id); loadDraft() }
                            }.controlSize(.mini)
                        }
                    }
                    Text(skill.description).font(.subheadline).foregroundStyle(.secondary)
                    if let body = skill.bodyMarkdown, !body.isEmpty {
                        Text(body)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                    }
                    Text("Globs: \(skill.fileGlobs.joined(separator: ", ")) • SHA-256: \(skill.sha256.prefix(12))…")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.tertiary)
                }
                .padding(.vertical, 6)
            }
        }
    }

    private var sharedContextPacksPane: some View {
        HSplitView {
            VStack(spacing: 0) {
                HStack {
                    Text("Shared Packs").font(.caption.weight(.semibold))
                    Spacer()
                    Button("+ New Pack") { showNewPackSheet = true }
                        .controlSize(.small)
                }
                .padding(10)
                Divider()
                List(store.sharedContextPacks, selection: $selectedSharedPackID) { pack in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(pack.name).font(.caption.weight(.semibold))
                        Text("\(pack.repoIDs.count) repo(s) attached").font(.caption2).foregroundStyle(.secondary)
                    }
                    .tag(pack.id)
                }
                .listStyle(.inset)
            }
            .frame(minWidth: 220, idealWidth: 260, maxWidth: 320, maxHeight: .infinity)

            if let idx = store.sharedContextPacks.firstIndex(where: { $0.id == selectedSharedPackID }) ?? store.sharedContextPacks.indices.first {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            TextField("Pack Name", text: $store.sharedContextPacks[idx].name)
                                .font(.title3.weight(.bold))
                                .textFieldStyle(.roundedBorder)
                            Button("Save Shared Pack") {
                                store.saveSharedContextPack(store.sharedContextPacks[idx])
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        TextField("Description", text: $store.sharedContextPacks[idx].description)
                            .textFieldStyle(.roundedBorder)
                        GroupBox("Shared Markdown Context (Loaded Across All Attached Repos)") {
                            TextEditor(text: $store.sharedContextPacks[idx].markdown)
                                .font(.system(size: 12, design: .monospaced))
                                .frame(minHeight: 220)
                        }
                        GroupBox("Attached Repositories") {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(store.repositories) { repo in
                                    let on = store.sharedContextPacks[idx].repoIDs.contains(repo.id)
                                    Toggle(repo.name, isOn: Binding(
                                        get: { on },
                                        set: { val in
                                            if val && !store.sharedContextPacks[idx].repoIDs.contains(repo.id) {
                                                store.sharedContextPacks[idx].repoIDs.append(repo.id)
                                            } else if !val {
                                                store.sharedContextPacks[idx].repoIDs.removeAll { $0 == repo.id }
                                            }
                                        }
                                    ))
                                    .toggleStyle(.checkbox)
                                    .font(.caption.monospaced())
                                }
                            }
                            .padding(6)
                        }
                    }
                    .padding(20)
                }
            }
        }
    }

    private var newSkillSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Create New Specialist Skill (`SKILL.md`)").font(.title3.weight(.bold))
            Text("Create a SKILL.md reviewer in the local skills folder. Enable it for Auto mode or select it manually.")
                .font(.caption).foregroundStyle(.secondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Text("Templates:").font(.caption2).foregroundStyle(.secondary)
                    Button("Kubernetes Policy") {
                        skillName = "Kubernetes Rollout & RBAC Guard"
                        skillDesc = "Audits PodSecurity, RBAC verbs, resource limits, probes, PDBs, and rollout safety."
                        skillGlobs = "**/k8s/**, **/*.yaml, **/*.yml, **/Chart.yaml, **/kustomization.yaml"
                        skillSeverity = .high
                        skillBody = "# Kubernetes Policy Guard\n- Reject cluster-admin bindings, hostPath mounts, and privileged containers.\n- Require readiness/liveness probes, CPU/memory limits, and PDBs on critical workloads.\n- Verify rollout ordering and selector/label consistency."
                    }.controlSize(.mini)
                    Button("Intent & Scope") {
                        skillName = "Intent & Acceptance Verifier"
                        skillDesc = "Verifies that code changes match PR intent and catches scope drift."
                        skillGlobs = "**/*"
                        skillSeverity = .medium
                        skillBody = "# Intent & Acceptance Verifier\n- Map each stated PR goal and acceptance criterion to exact changed lines.\n- Flag scope creep, silent behavior changes, or unimplemented edge cases."
                    }.controlSize(.mini)
                    Button("Blast Radius") {
                        skillName = "Downstream Blast Radius Tracer"
                        skillDesc = "Traces shared contracts, cross-service callers, config keys, and rollback risk."
                        skillGlobs = "**/api/**, **/config/**, **/*.sql, **/*.proto"
                        skillSeverity = .high
                        skillBody = "# Blast Radius Tracer\n- Trace modified symbols, routes, flags, and schemas to downstream callers.\n- Identify mixed-version rollout hazards and irreversible rollback paths."
                    }.controlSize(.mini)
                    Button("Logic & Contract") {
                        skillName = "Logic & Contract Verifier"
                        skillDesc = "Checks state transitions, boundary conditions, invariants, and error contracts."
                        skillGlobs = "**/*.go, **/*.swift, **/*.ts, **/*.py, **/*.rs"
                        skillSeverity = .high
                        skillBody = "# Logic & Contract Verifier\n- Evaluate concrete inputs below, at, and above changed boundaries.\n- Verify state transitions, idempotency, and error return contracts."
                    }.controlSize(.mini)
                    Button("Security Audit") {
                        skillName = "Security Boundary Audit"
                        skillDesc = "Flags auth bypasses, SSRF, secret leaks, and command injection."
                        skillGlobs = "**/auth/**, **/api/**, **/*handler*"
                        skillSeverity = .critical
                        skillBody = "# Security Boundary Audit\n- Block plaintext secrets/tokens in code or logs.\n- Verify authorization on every modified route.\n- Validate external URLs against SSRF."
                    }.controlSize(.mini)
                    Button("Go Concurrency") {
                        skillName = "Go Goroutine & Mutex Guard"
                        skillDesc = "Catches leaked goroutines, unclosed channels, and lock inversion."
                        skillGlobs = "**/*.go"
                        skillSeverity = .high
                        skillBody = "# Go Concurrency Guard\n- Ensure every spawned goroutine respects context cancellation.\n- Verify mutex unlock via defer on all error paths.\n- Flag data races on shared map/slice mutations."
                    }.controlSize(.mini)
                }
            }

            Form {
                TextField("Skill Name", text: $skillName)
                TextField("Short Description", text: $skillDesc)
                TextField("File Globs (comma-separated)", text: $skillGlobs)
                Picker("Default Severity", selection: $skillSeverity) {
                    ForEach(FindingSeverity.allCases, id: \.self) { sev in
                        Text(sev.displayName).tag(sev)
                    }
                }
            }
            Text("SKILL.md Instructions (Markdown):").font(.caption.weight(.semibold))
            TextEditor(text: $skillBody)
                .font(.system(size: 12, design: .monospaced))
                .frame(height: 160)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.25)))

            HStack {
                Button("Cancel") { showNewSkillSheet = false }
                Spacer()
                Button("Save Skill") {
                    let globs = skillGlobs.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                    let pack = SkillPack(
                        id: "skill-\(UUID().uuidString.prefix(8).lowercased())",
                        name: skillName.trimmingCharacters(in: .whitespaces),
                        description: skillDesc.isEmpty ? "Custom specialist review skill" : skillDesc,
                        fileGlobs: globs.isEmpty ? ["**/*"] : globs,
                        defaultSeverity: skillSeverity,
                        sourcePath: "",
                        sha256: "",
                        bodyMarkdown: skillBody
                    )
                    Task {
                        if await store.saveSkillPack(pack) {
                            selectedReviewerID = pack.id
                            loadDraft()
                            skillName = ""
                            skillDesc = ""
                            showNewSkillSheet = false
                            studioTab = 0
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(skillName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 560)
    }

    private var newSharedPackSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Create Shared Context Pack").font(.title3.weight(.bold))
            TextField("Pack Name (e.g. Platform API Standards)", text: $packName).textFieldStyle(.roundedBorder)
            TextField("Short Description", text: $packDesc).textFieldStyle(.roundedBorder)
            TextEditor(text: $packMarkdown)
                .font(.system(size: 12, design: .monospaced))
                .frame(height: 160)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.25)))
            HStack {
                Button("Cancel") { showNewPackSheet = false }
                Spacer()
                Button("Create Pack") {
                    let p = SharedContextPack(name: packName, description: packDesc, markdown: packMarkdown)
                    store.saveSharedContextPack(p)
                    selectedSharedPackID = p.id
                    packName = ""
                    packDesc = ""
                    showNewPackSheet = false
                }
                .buttonStyle(.borderedProminent)
                .disabled(packName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    private func modeColor(_ mode: String) -> Color {
        switch mode {
        case "blocking": .red
        case "advisory": .orange
        default: .blue
        }
    }
}

// MARK: - Integrations Workspace

struct IntegrationsWorkspaceView: View {
    @Bindable var store: AppStore
    @Environment(\.openSettings) private var openSettings
    @State private var ghAuthTab = 0 // 0 = Browser OAuth (Device Flow), 1 = 1-Click Browser Token
    @State private var ghClientID = ""
    @State private var ghHostURL = "https://github.com"
    @State private var ghPAT = ""
    @State private var ghBaseURL = "https://api.github.com"
    @State private var newProvider: ProviderKind = .github
    @State private var newName = ""
    @State private var newURL = "https://api.github.com"
    @State private var readSecret = ""
    @State private var consentAccepted = false
    @State private var showAddSheet = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Integrations, Gateways & Data Transfers").font(.title2.weight(.bold))
                        Text("Connect your personal GitHub in the browser to pull your repos & live PRs, then add any GitLab host, model API, Ollama, or LiteLLM gateway.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Discover Tools") {
                        Task { await store.discoverSelectedTools(["git", "gh", "glab", "agy", "codex", "claude", "gemini", "opencode", "ollama", "node"]) }
                    }
                    Button("Status, Tests & Auto-Detectors (⌘,)") {
                        openSettings()
                    }
                    Button("Add Integration") { showAddSheet = true }
                        .buttonStyle(.borderedProminent)
                }

                // Highlighted Operating Mode & Auto-Detectors Banner
                GroupBox("Operating Mode & Code-Change Auto-Detectors") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            ForEach(WorkspacePurpose.allCases) { purpose in
                                let active = store.settings.reviewPurpose == purpose
                                Button {
                                    store.settings.workspacePurpose = purpose
                                    Task { await store.saveExecutionSettings() }
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: purpose.sfSymbol)
                                            .foregroundStyle(active ? Color.accentColor : .secondary)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(purpose.displayName).font(.caption.weight(.semibold))
                                            Text(purpose == .openSource ? "Public PRs · Fork & API compat" : (purpose == .enterprise ? "Custom hosts · Okta/SSO · Gateways" : "Local loop · Intent & Logic"))
                                                .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                        }
                                        Spacer()
                                        if active {
                                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                                        }
                                    }
                                    .padding(9)
                                    .frame(maxWidth: .infinity)
                                    .background(active ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(active ? Color.accentColor : Color.secondary.opacity(0.16), lineWidth: active ? 1.5 : 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        HStack {
                            Label(
                                store.settings.riskAdaptiveSelection
                                    ? "Auto-Detectors ON · Automatically picks specialists (Kubernetes, Security, Intent, Blast Radius, Logic/Contract, Custom Skills) & model tier per diff."
                                    : "Auto-Detectors paused — using manual specialist selection.",
                                systemImage: "wand.and.stars"
                            )
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            Spacer()
                            Button("Configure Auto-Detectors & Test All ↗") {
                                openSettings()
                            }
                            .controlSize(.small)
                        }
                    }
                    .padding(6)
                }

                // Prominent Personal GitHub Browser OAuth + 1-Click Token Card
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        Image(systemName: "person.badge.key.fill")
                            .font(.title2)
                            .foregroundStyle(Color.acrevCyan)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 8) {
                                Text("Connect Personal GitHub")
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                if let user = store.connectedGitHubUser {
                                    Text("CONNECTED · @\(user.login)")
                                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(Color(red: 0.30, green: 0.96, blue: 0.68))
                                        .padding(.horizontal, 7).padding(.vertical, 2)
                                        .background(Color.green.opacity(0.18), in: Capsule())
                                }
                            }
                            Text("Sign in via GitHub Browser OAuth (Device Flow — zero server, zero client secret) or generate a pre-filled token in 1 click.")
                                .font(.caption)
                                .foregroundStyle(Color.white.opacity(0.75))
                        }
                        Spacer()
                        if store.connectedGitHubUser != nil {
                            Button("Open My Repos →") {
                                store.selectedSection = .repositories
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Color(red: 0.14, green: 0.68, blue: 0.44))
                        }
                    }

                    HStack(spacing: 12) {
                        Picker("GitHub Sign-In Mode", selection: $ghAuthTab) {
                            Text("Browser OAuth (Device Flow)").tag(0)
                            Text("1-Click Browser Token (Fastest)").tag(1)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(maxWidth: 420)

                        Spacer()

                        Button {
                            Task { await store.connectGitHubFromGHCLI() }
                        } label: {
                            Label("Reuse `gh` CLI Auth", systemImage: "terminal.fill")
                                .font(.caption.weight(.medium))
                        }
                        .buttonStyle(.bordered)
                        .tint(.white)
                        .controlSize(.small)
                        .disabled(store.githubBusy)
                    }

                    if ghAuthTab == 0 {
                        // Mode 0: True GitHub Browser OAuth Device Flow (RFC 8628)
                        if let session = store.githubDeviceSession {
                            // Live verification banner while waiting for browser authorization
                            HStack(spacing: 16) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("PASTE THIS CODE IN GITHUB BROWSER TAB")
                                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                                        .foregroundStyle(Color.acrevCyan)
                                    Text(session.userCode)
                                        .font(.system(size: 26, weight: .bold, design: .monospaced))
                                        .foregroundStyle(.white)
                                        .textSelection(.enabled)
                                }
                                Spacer()
                                HStack(spacing: 8) {
                                    if store.githubDevicePolling {
                                        ProgressView().controlSize(.small)
                                        Text("Waiting for approval…")
                                            .font(.caption)
                                            .foregroundStyle(Color.white.opacity(0.8))
                                    }
                                    Button("Copy Code") {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(session.userCode, forType: .string)
                                    }
                                    .buttonStyle(.bordered)
                                    .tint(.white)
                                    Button("Re-Open Browser ↗") {
                                        if let url = URL(string: session.verificationURI) {
                                            NSWorkspace.shared.open(url)
                                        }
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(Color.acrevCyan)
                                    Button("Cancel", role: .destructive) {
                                        store.cancelGitHubBrowserOAuth()
                                    }
                                    .buttonStyle(.bordered)
                                }
                            }
                            .padding(14)
                            .background(Color.acrevCyan.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.acrevCyan.opacity(0.45), lineWidth: 1))
                        } else {
                            VStack(alignment: .leading, spacing: 10) {
                                // 1-Click Create OAuth App helper strip
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("First time? Create your free ACRev OAuth App on GitHub (15 sec, one-time):")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.white)
                                        Text("Set Name = ACRev · Homepage = https://github.com · Callback = http://127.0.0.1/callback · check \"Enable Device Flow\" → copy Client ID.")
                                            .font(.caption2)
                                            .foregroundStyle(Color.white.opacity(0.68))
                                    }
                                    Spacer()
                                    Button("Create OAuth App on GitHub ↗") {
                                        store.openCreateGitHubOAuthAppInBrowser(hostBaseURL: ghHostURL)
                                    }
                                    .buttonStyle(.bordered)
                                    .tint(Color.acrevCyan)
                                    .controlSize(.small)
                                }
                                .padding(10)
                                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))

                                HStack(spacing: 10) {
                                    TextField("Public GitHub OAuth Client ID (e.g. Ov23li...)", text: $ghClientID)
                                        .textFieldStyle(.roundedBorder)
                                    Button {
                                        let id = ghClientID.isEmpty ? store.resolvedGitHubClientID : ghClientID
                                        Task {
                                            await store.startGitHubBrowserOAuth(
                                                clientID: id,
                                                hostBaseURL: ghHostURL,
                                                apiBaseURL: ghBaseURL
                                            )
                                        }
                                    } label: {
                                        if store.githubBusy {
                                            ProgressView().controlSize(.small)
                                        } else {
                                            Label("Sign in with GitHub in Browser ↗", systemImage: "safari.fill")
                                        }
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(Color.acrevCyan)
                                    .disabled((ghClientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && store.resolvedGitHubClientID.isEmpty) || store.githubBusy)
                                }
                            }
                        }
                    } else {
                        // Mode 1: 1-Click Pre-Filled GitHub Browser Token Flow (Zero OAuth App Setup)
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("No OAuth App needed — opens GitHub with scopes pre-selected (repo, read:user).")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white)
                                    Text("Click green 'Generate token' in your browser, copy it, then click 'Paste & Connect'.")
                                        .font(.caption2)
                                        .foregroundStyle(Color.white.opacity(0.68))
                                }
                                Spacer()
                                Button("Open GitHub Token Page ↗") {
                                    store.openCreateGitHubTokenInBrowser(hostBaseURL: ghHostURL)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(Color.acrevCyan)
                                .controlSize(.small)
                            }
                            .padding(10)
                            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))

                            HStack(spacing: 10) {
                                SecureField("ghp_... or github_pat_... (saved securely, never in SQLite)", text: $ghPAT)
                                    .textFieldStyle(.roundedBorder)
                                Button("Paste & Connect") {
                                    let candidate = ghPAT.isEmpty
                                        ? (NSPasteboard.general.string(forType: .string) ?? "")
                                        : ghPAT
                                    let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
                                    guard !trimmed.isEmpty else {
                                        store.githubStatusMessage = "Clipboard is empty — generate and copy your token in GitHub first."
                                        return
                                    }
                                    ghPAT = trimmed
                                    let base = ghBaseURL
                                    Task {
                                        await store.connectPersonalGitHub(token: trimmed, baseURL: base)
                                        if store.connectedGitHubUser != nil { ghPAT = "" }
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(Color(red: 0.14, green: 0.68, blue: 0.44))
                                .disabled(store.githubBusy)
                            }
                        }
                    }

                    if let msg = store.githubStatusMessage {
                        Text(msg)
                            .font(.caption.monospaced())
                            .foregroundStyle(store.connectedGitHubUser != nil ? Color(red: 0.35, green: 0.96, blue: 0.70) : .orange)
                    }
                    if !store.githubRepos.isEmpty {
                        Text("Synced \(store.githubRepos.count) repo(s): \(store.githubRepos.prefix(5).map(\.fullName).joined(separator: ", "))\(store.githubRepos.count > 5 ? "…" : "")")
                            .font(.caption2)
                            .foregroundStyle(Color.white.opacity(0.72))
                    }
                }
                .padding(18)
                .heroBannerStyle()
                .onAppear {
                    if ghClientID.isEmpty && !store.resolvedGitHubClientID.isEmpty {
                        ghClientID = store.resolvedGitHubClientID
                    }
                }

                // Live AI Runtime Status & Quick-Connect Strip (Ollama / Antigravity / Remote Gateways)
                GroupBox("Active AI Execution Runtime (Zero-Friction Local & Cloud)") {
                    HStack(spacing: 14) {
                        Image(systemName: store.localOllamaModels.isEmpty ? "cpu" : "checkmark.seal.fill")
                            .font(.title3)
                            .foregroundStyle(store.localOllamaModels.isEmpty ? .orange : .green)
                        VStack(alignment: .leading, spacing: 2) {
                            if !store.localOllamaModels.isEmpty {
                                Text("Local Ollama Ready · \(store.localOllamaModels.count) model(s) detected on 127.0.0.1:11434")
                                    .font(.subheadline.weight(.semibold))
                                Text("Installed: \(store.localOllamaModels.prefix(4).joined(separator: ", ")) — Check the selected model and gateway before sending code.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("No local Ollama models detected yet")
                                    .font(.subheadline.weight(.semibold))
                                Text("Start Ollama locally, install Antigravity CLI (`agy`), or add an OpenAI / Anthropic / Gemini / LiteLLM key via 'Add Integration'.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button("Add Cloud Model / Gateway") {
                            newProvider = .openai
                            newURL = ProviderKind.openai.defaultBaseURL ?? ""
                            showAddSheet = true
                        }
                        .controlSize(.small)
                    }
                    .padding(6)
                }

                // External Triggers Hub (Orca, T3, Rex, IDEs, Terminals, MCP & OTLP Endpoints)
                GroupBox("External Triggers — Orca, T3, Rex, IDEs, MCP & OTLP Traces/Logs") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("ACRev runs 100% standalone. Developers can stay in Orca, T3, Rex, Cursor, Antigravity, VS Code, Zed, or any terminal and trigger local reviews here — with optional OTLP traces & structured logs exported to your observability endpoint.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        triggerSnippetRow(
                            title: "1. CLI Trigger (Orca / T3 / Rex / Terminal / Git Hook)",
                            command: "acrev review --repo . --uncommitted --source rex --wait --json"
                        )
                        triggerSnippetRow(
                            title: "2. Native Stdio MCP Server (Orca / T3 / Rex / Cursor / Antigravity / Claude / Zed)",
                            command: #"{"mcpServers":{"acrev":{"command":"~/.local/bin/acrev","args":["mcp-serve"]}}}"#
                        )
                        triggerSnippetRow(
                            title: "3. macOS Deep Link (Browser Extensions, Raycast, IDE Commands)",
                            command: #"open "acrev://review?url=https://github.com/owner/repo/pull/42&source=orca""#
                        )

                        HStack {
                            Image(systemName: store.settings.telemetry.enabled ? "waveform.path.ecg.rectangle.fill" : "waveform.path.ecg")
                                .foregroundStyle(store.settings.telemetry.enabled ? .green : .secondary)
                            Text(store.settings.telemetry.enabled
                                 ? "OTLP Traces (/v1/traces) & Logs (/v1/logs) exporting to \(store.settings.telemetry.endpointURL)"
                                 : "OTLP Traces & Logs export is off by default — enable in Settings (⌘,) to forward to Grafana, Datadog, Honeycomb, Langfuse, or Jaeger.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Install CLI Symlink") {
                                store.installCLISymlink()
                                store.bannerMessage = store.cliInstallStatus
                            }
                            .controlSize(.small)
                        }
                    }
                    .padding(6)
                }

                if !store.discoveryResults.isEmpty {
                    GroupBox("Safe Tool Discovery (No Shell Startup Scripts Executed)") {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 8)], spacing: 8) {
                            ForEach(store.discoveryResults) { item in
                                HStack {
                                    Image(systemName: item.found ? "checkmark.circle.fill" : "minus.circle")
                                        .foregroundStyle(item.found ? .green : .secondary)
                                    Text(item.toolName).font(.caption.monospaced().weight(.semibold))
                                    Spacer()
                                    if item.authDetected {
                                        Text("Auth").font(.caption2.weight(.bold)).foregroundStyle(.orange)
                                    }
                                    Text(item.found ? "Found" : "Missing").font(.caption2).foregroundStyle(.secondary)
                                }
                                .padding(8)
                                .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                            }
                        }
                        .padding(4)
                    }
                }

                GroupBox("Configured Instances") {
                    if store.integrations.isEmpty {
                        ContentUnavailableView("No External Integrations", systemImage: "link")
                    } else {
                        VStack(spacing: 0) {
                            ForEach(store.integrations) { item in
                                HStack(alignment: .top, spacing: 12) {
                                    Image(systemName: item.provider.sfSymbol).foregroundStyle(Color.accentColor).padding(.top, 2)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("\(item.instanceName) (\(item.provider.displayName))").font(.headline)
                                        Text(item.baseURL).font(.caption.monospaced()).foregroundStyle(.secondary)
                                        Text(item.provider.dataTransferDisclosure).font(.caption2).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    HStack {
                                        Button("Test") { Task { await store.testIntegration(id: item.id) } }.controlSize(.small)
                                        Button("Remove", role: .destructive) { Task { await store.removeIntegration(id: item.id) } }.controlSize(.small)
                                    }
                                }
                                .padding(.vertical, 8)
                                if item.id != store.integrations.last?.id { Divider() }
                            }
                        }
                        .padding(4)
                    }
                }
            }
            .padding(20)
        }
        .navigationTitle("Integrations")
        .sheet(isPresented: $showAddSheet) {
            Form {
                Picker("Provider", selection: $newProvider) {
                    ForEach(ProviderKind.allCases) { p in Text(p.displayName).tag(p) }
                }
                .onChange(of: newProvider) { _, p in newURL = p.defaultBaseURL ?? "" }
                TextField("Instance Name", text: $newName)
                TextField("Base URL (supports enterprise hosts)", text: $newURL)
                SecureField("Read-Only Token (Keychain)", text: $readSecret)
                Text(newProvider.dataTransferDisclosure).font(.caption).foregroundStyle(.secondary)
                Toggle("I understand what data transfers to this endpoint", isOn: $consentAccepted)
                HStack {
                    Button("Cancel") { showAddSheet = false }
                    Spacer()
                    Button("Save to Keychain") {
                        let cfg = IntegrationConfig(
                            id: "int-\(UUID().uuidString.prefix(8).lowercased())",
                            provider: newProvider,
                            instanceName: newName.isEmpty ? newProvider.displayName : newName,
                            baseURL: newURL,
                            authMode: "keychain_split",
                            dataTransferConsentAccepted: consentAccepted
                        )
                        Task {
                            await store.saveIntegration(cfg, readSecret: readSecret.isEmpty ? nil : readSecret, publishSecret: nil)
                            showAddSheet = false
                            readSecret = ""
                            consentAccepted = false
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!consentAccepted)
                }
            }
            .padding(20)
            .frame(width: 480)
        }
    }

    private func triggerSnippetRow(title: String, command: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.caption.weight(.semibold))
                Spacer()
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(command, forType: .string)
                    store.bannerMessage = "Copied: \(title)"
                }
                .controlSize(.mini)
            }
            Text(command)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
        }
    }
}

// MARK: - Usage, Token Stats & Audit Log (Local-First)

struct StatsAndAuditView: View {
    @Bindable var store: AppStore
    @State private var confirmResetStats = false
    @State private var confirmFactoryReset = false

    private var totalTokens: Int {
        store.jobs.flatMap(\.agentRuns).reduce(0) { $0 + $1.inputTokens + $1.outputTokens }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Usage, Token Stats & Audit Log").font(.title2.weight(.bold))
                        Text("Local SQLite summary only. For distributed tracing or dashboards, export OpenTelemetry (OTLP/HTTP) in Settings.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Refresh") { Task { await store.refreshAll() } }
                    Button("Reset Stats & PRs", role: .destructive) { confirmResetStats = true }
                        .buttonStyle(.bordered)
                    Button("Factory Reset…", role: .destructive) { confirmFactoryReset = true }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 12)], spacing: 12) {
                    statTile("PRs / MRs Reviewed", "\(store.jobs.count)")
                    statTile("Kept Findings", "\(store.jobs.reduce(0) { $0 + $1.findingsCount })")
                    statTile("Total Tokens", NumberFormatter.localizedString(from: NSNumber(value: totalTokens), number: .decimal))
                    statTile("Fleet Spend", String(format: "$%.4f", store.totalFleetSpendUSD))
                    statTile("Avg Specialists Completed", store.averageCoverageScore.map { "\($0)%" } ?? "—")
                    statTile("Engine Footprint", String(format: "%.1f MB", store.serviceStatus.memoryFootprintMB))
                }

                GroupBox("By Agent Harness") {
                    VStack(spacing: 6) {
                        ForEach(AgentKind.allCases) { kind in
                            let matching = store.reviewers.filter { $0.agentKind == kind }
                            let runs = matching.reduce(0) { $0 + $1.runsCount }
                            let spend = matching.reduce(0) { $0 + $1.totalSpendUSD }
                            if runs > 0 {
                                HStack {
                                    Text(kind.displayName).font(.subheadline.weight(.medium))
                                    Spacer()
                                    Text("\(runs) runs").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                    Text(String(format: "$%.2f", spend)).font(.caption.monospacedDigit().weight(.semibold)).frame(width: 72, alignment: .trailing)
                                }
                            }
                        }
                    }
                    .padding(6)
                }

                GroupBox("Recent Local Event & Audit Trail") {
                    if store.recentEvents.isEmpty {
                        Text("No events captured in this session yet.").font(.caption).foregroundStyle(.secondary).padding(8)
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(store.recentEvents.reversed().prefix(15)) { evt in
                                HStack {
                                    Text(evt.kind).font(.caption2.monospaced().weight(.semibold)).frame(width: 140, alignment: .leading)
                                    Text(evt.message).font(.caption2).foregroundStyle(.secondary)
                                    Spacer()
                                    Text(evt.timestamp.formatted(date: .omitted, time: .shortened)).font(.caption2.monospacedDigit()).foregroundStyle(.tertiary)
                                }
                            }
                        }
                        .padding(6)
                    }
                }
            }
            .padding(20)
        }
        .navigationTitle("Stats & Audit")
        .confirmationDialog("Reset PR History & Cost Stats?", isPresented: $confirmResetStats, titleVisibility: .visible) {
            Button("Reset Stats & History", role: .destructive) {
                Task { await store.resetStatsAndReviews() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Clears all review jobs, findings, diffs, and cost/run counters ($0.00). Integrations, Keychain tokens, repos, and skills are preserved.")
        }
        .confirmationDialog("Factory Reset to Brand-New Install?", isPresented: $confirmFactoryReset, titleVisibility: .visible) {
            Button("Erase Everything & Start Fresh", role: .destructive) {
                Task { await store.factoryResetApp() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Wipes all Keychain credentials, integrations, repositories, cached Git mirrors/worktrees, PR history, cost stats, and settings, then restarts First-Run Onboarding.")
        }
    }

    private func statTile(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title2.weight(.bold).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
    }
}
