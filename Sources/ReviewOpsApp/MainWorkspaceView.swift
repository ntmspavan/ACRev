import SwiftUI

struct MainWorkspaceView: View {
    @Bindable var store: AppStore
    let openCommandPalette: () -> Void
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Group {
            if store.showOnboarding {
                // Full-canvas glossy DMG-style onboarding flow — zero cramped modal clipping!
                OnboardingView(store: store)
            } else {
                NavigationSplitView(columnVisibility: $store.columnVisibility) {
                        List(SidebarSection.allCases, selection: $store.selectedSection) { section in
                            HStack {
                                Label(section.rawValue, systemImage: section.sfSymbol)
                                Spacer()
                                if section == .reviews && !store.jobs.isEmpty {
                                    Text("\(store.jobs.count)")
                                        .font(.caption2.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1)
                                        .background(Color.secondary.opacity(0.14), in: Capsule())
                                }
                            }
                            .tag(section)
                        }
                        .listStyle(.sidebar)
                        .navigationSplitViewColumnWidth(min: 195, ideal: 220, max: 260)
                        .safeAreaInset(edge: .bottom) {
                            VStack(spacing: 6) {
                                Button {
                                    openSettings()
                                } label: {
                                    HStack {
                                        Label("Settings", systemImage: "gearshape")
                                        Spacer()
                                        Text("⌘,").font(.caption2.monospaced()).foregroundStyle(.secondary)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .padding(.horizontal, 10)
                                .padding(.top, 6)

                                Divider()

                                HStack(spacing: 8) {
                                    LivePulseDot(color: store.serviceStatus.running ? .green : .red, size: 6, pulsing: store.serviceStatus.running)
                                    Text(store.serviceStatus.running ? "Engine ready" : "Engine stopped")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Button {
                                        openCommandPalette()
                                    } label: {
                                        Text("⌘K").font(.caption2.monospaced())
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                }
                                .padding(.horizontal, 10)
                                .padding(.bottom, 8)
                            }
                            .background(.bar)
                        }
                    } detail: {
                        VStack(spacing: 0) {
                            if store.tourActive {
                                GuidedTourBanner(store: store)
                            }
                            if let msg = store.bannerMessage {
                                HStack(spacing: 8) {
                                    Image(systemName: "info.circle.fill").foregroundStyle(Color.accentColor)
                                    Text(msg).font(.caption).lineLimit(2)
                                    Spacer()
                                    Button {
                                        store.bannerMessage = nil
                                    } label: {
                                        Image(systemName: "xmark").font(.caption2)
                                    }
                                    .buttonStyle(.borderless)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 6)
                                .background(.bar)
                                Divider()
                            }

                            Group {
                                switch store.selectedSection {
                                case .commandCenter:
                                    CommandCenterView(store: store)
                                case .reviews:
                                    ReviewsWorkspaceView(store: store)
                                case .repositories:
                                    RepositoriesWorkspaceView(store: store)
                                case .agentStudio:
                                    AgentStudioView(store: store)
                                case .integrations:
                                    IntegrationsWorkspaceView(store: store)
                                case .statsAndAudit:
                                    StatsAndAuditView(store: store)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .searchable(text: $store.searchQuery, prompt: "Search reviews, repos, PR numbers…")
            }
        }
        .sheet(isPresented: $store.showBatchSheet) {
            BatchSubmissionSheet(store: store)
        }
        .task {
            await store.start()
        }
    }
}
