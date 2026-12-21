// Replay the controlled example in the browser. No requests or repository writes.
const fix = document.getElementById('fix');
fix.addEventListener('click', () => {
  const fixed = fix.getAttribute('aria-pressed') !== 'true';
  const age = 15 * 60;
  const valid = fixed ? age < 15 * 60 : age <= 15 * 60;
  fix.setAttribute('aria-pressed', String(fixed));
  fix.textContent = fixed ? 'Show original' : 'Try the fix →';
  document.getElementById('operator').textContent = fixed ? '<' : '<=';
  document.getElementById('finding-title').textContent = fixed ? 'The link now expires at exactly 15:00.' : 'At exactly 15:00 the link still works.';
  document.getElementById('finding-body').textContent = fixed ? 'Using < excludes 900 seconds. A test at exactly 15 minutes protects this rule.' : 'The tests check 14 and 16 minutes. Neither checks the instant the link should expire.';
  document.getElementById('actual').textContent = valid ? 'Accepted' : 'Expired';
  document.getElementById('boundary').classList.toggle('mismatch', valid);
  document.getElementById('change-note').textContent = valid ? 'Expected at 15:00 · Expired' : 'All three checks now pass';
});
const walkthrough = document.getElementById('walkthrough');
const video = walkthrough.querySelector('video');
document.getElementById('watch').addEventListener('click', () => {
  walkthrough.showModal();
  video.play().catch(() => { /* The native controls remain available. */ });
});
walkthrough.addEventListener('close', () => video.pause());

// 2. Interactive Screenshot Tabs & Live PR Simulation
const screens = {
  'merge-radar': {
    src: 'assets/screen-merge-radar.png',
    title: 'Merge Radar — Live Review Activity, 5-Stage Pipeline Rail & Triage Board',
    desc: 'Illustrated queue showing reviews waiting, active jobs, and completed work.',
  },
  'diff-evidence': {
    src: 'assets/screen-diff-evidence.png',
    title: '4-Column Native AppKit Diff Viewer & Verified Evidence Cards',
    desc: 'Inspect side-by-side diffs and referenced finding locations, then decide whether to approve them locally.',
  },
  'agent-studio': {
    src: 'assets/screen-agent-studio.png',
    title: 'Agent Studio — 12 Specialists, Custom SKILL.md & Dynamic Repo Context',
    desc: 'Manage reusable reviewer skills in folders and choose a runtime when submitting a review.',
  },
  'github-oauth': {
    src: 'assets/screen-github-oauth.png',
    title: '1-Click GitHub Browser OAuth (Device Flow) & Local Ollama Discovery',
    desc: 'Connect GitHub with zero backend server, reuse gh CLI auth, or run reviews on your Mac with a local Ollama model.',
  },
  'walkthrough-gif': {
    src: 'assets/acrev-demo.gif',
    title: 'Animated Product Walkthrough — End-to-End Local Review Workflow',
    desc: 'Illustrated preview using synthetic review fixtures.',
  },
};

document.querySelectorAll('.tab-btn').forEach((btn) => {
  btn.addEventListener('click', () => {
    document.querySelectorAll('.tab-btn').forEach((b) => {
      b.classList.remove('active');
      b.setAttribute('aria-selected', 'false');
    });
    btn.classList.add('active');
    btn.setAttribute('aria-selected', 'true');
    const data = screens[btn.dataset.screen];
    if (!data) return;
    document.getElementById('showcaseImg').src = data.src;
    document.getElementById('showcaseTitle').textContent = data.title;
    document.getElementById('showcaseDesc').textContent = data.desc;
  });
});

let simTimer = null;
document.getElementById('simulatePRBtn')?.addEventListener('click', () => {
  const banner = document.getElementById('simBanner');
  const caption = document.getElementById('simCaption');
  const steps = Array.from(document.querySelectorAll('.sim-step'));
  banner.classList.remove('hidden');
  if (simTimer) clearInterval(simTimer);

  const captions = [
    'git clone --bare --depth=50 + worktree add --detach worktrees/job-412 (hooks disabled, APFS safe)',
    'Risk-Adaptive Router matched payment + auth paths -> Selected Security, Correctness, Database, Testing',
    'Illustrated specialist reviewer runs using configured runtimes...',
    'Illustration: compare proposed findings with the changed code.',
    'Illustration: findings ready for a local approval decision.',
  ];

  let stepIdx = 0;
  function renderStep() {
    steps.forEach((el, idx) => {
      el.classList.remove('active', 'done');
      if (idx < stepIdx) el.classList.add('done');
      if (idx === stepIdx) el.classList.add('active');
    });
    caption.textContent = captions[stepIdx];
    if (stepIdx === 3) {
      document.querySelector('[data-screen="diff-evidence"]')?.click();
    }
    if (stepIdx >= steps.length - 1) {
      steps[stepIdx].classList.remove('active');
      steps[stepIdx].classList.add('done');
      clearInterval(simTimer);
      simTimer = null;
    }
    stepIdx += 1;
  }
  renderStep();
  simTimer = setInterval(renderStep, 1250);
});

// 3. Interactive Risk-Adaptive Router Playground (mirrors RiskAdaptiveSelector.swift)
const allSpecialists = [
  { id: 'security', name: 'Security', desc: 'AuthN/AuthZ, SSRF, secrets' },
  { id: 'correctness', name: 'Correctness', desc: 'Logic bugs & edge cases' },
  { id: 'reliability', name: 'Reliability', desc: 'Retries, timeouts, recovery' },
  { id: 'performance', name: 'Performance', desc: 'Latency, N+1, allocations' },
  { id: 'architecture', name: 'Architecture', desc: 'Boundaries & modularity' },
  { id: 'concurrency', name: 'Concurrency', desc: 'Races, deadlocks, actors' },
  { id: 'testing', name: 'Testing', desc: 'Regression coverage' },
  { id: 'database', name: 'Database', desc: 'SQL, migrations, integrity' },
  { id: 'api', name: 'API Compat', desc: 'Contracts & wire formats' },
  { id: 'requirements', name: 'Requirements', desc: 'Ticket & AC alignment' },
  { id: 'quality', name: 'Code Quality', desc: 'Conventions & clarity' },
  { id: 'docs', name: 'Documentation', desc: 'README & runbook sync' },
];

const sampleFiles = [
  { path: 'auth/oauth_verifier.go', roles: ['security', 'correctness', 'testing'], reason: 'Authentication / access-control surface modified' },
  { path: 'migrations/004_ledger.sql', roles: ['database', 'reliability', 'performance'], reason: 'Database query or migration surface modified' },
  { path: 'k8s/deployment.yaml', roles: ['reliability', 'security', 'architecture'], reason: 'Infrastructure / deployment manifest modified' },
  { path: 'api/v2/routes_handler.ts', roles: ['api', 'correctness', 'docs'], reason: 'API contract or route handler modified' },
  { path: 'worker/pool_mutex.go', roles: ['concurrency', 'performance', 'reliability'], reason: 'Concurrent / async execution surface modified' },
  { path: 'payments/refund_webhook.swift', roles: ['correctness', 'security', 'database'], reason: 'Financial / payment processing surface modified' },
  { path: 'docs/ARCHITECTURE.md', roles: ['docs', 'requirements'], reason: 'Documentation change detected' },
];

const selectedFiles = new Set(['auth/oauth_verifier.go', 'payments/refund_webhook.swift']);

function renderRouter() {
  const chipsEl = document.getElementById('fileChips');
  const gridEl = document.getElementById('specialistGrid');
  const reasonsEl = document.getElementById('routerReasons');
  if (!chipsEl || !gridEl) return;

  chipsEl.innerHTML = '';
  sampleFiles.forEach((f) => {
    const btn = document.createElement('button');
    btn.className = 'file-chip' + (selectedFiles.has(f.path) ? ' selected' : '');
    btn.setAttribute('aria-pressed', String(selectedFiles.has(f.path)));
    btn.textContent = f.path;
    btn.addEventListener('click', () => {
      if (selectedFiles.has(f.path)) {
        if (selectedFiles.size > 1) selectedFiles.delete(f.path);
      } else {
        selectedFiles.add(f.path);
      }
      renderRouter();
      chipsEl.children[sampleFiles.indexOf(f)].focus({ preventScroll: true });
    });
    chipsEl.appendChild(btn);
  });

  const activeRoles = new Set();
  const reasons = [];
  sampleFiles.forEach((f) => {
    if (selectedFiles.has(f.path)) {
      f.roles.forEach((r) => activeRoles.add(r));
      reasons.push(f.reason);
    }
  });

  document.getElementById('selectedCount').textContent = `${activeRoles.size} / 12`;
  const fewer = 12 - activeRoles.size;
  document.getElementById('savingsPct').textContent = `${fewer} fewer`;
  reasonsEl.innerHTML = reasons.map((r) => `<div>• ${r}</div>`).join('');

  gridEl.innerHTML = '';
  allSpecialists.forEach((sp) => {
    const card = document.createElement('div');
    card.className = 'spec-card' + (activeRoles.has(sp.id) ? ' active' : '');
    card.innerHTML = `<div class="spec-name">${sp.name}</div><div class="spec-desc">${sp.desc}</div>`;
    gridEl.appendChild(card);
  });
}
renderRouter();

// 4. Install Code Tabs + Clipboard Copy
const installSnippets = {
  source: `git clone https://github.com/ntmspavan/ACRev.git
cd ACRev
make doctor && make build && make run`,
  dmg: `# Run in a new download directory
curl -fLO https://github.com/ntmspavan/ACRev/releases/download/v1.0.1/ReviewOps-1.0.1-arm64.dmg
curl -fLO https://github.com/ntmspavan/ACRev/releases/download/v1.0.1/ReviewOps-1.0.1-arm64.dmg.sha256
shasum -a 256 -c ReviewOps-1.0.1-arm64.dmg.sha256 && open ReviewOps-1.0.1-arm64.dmg
# Drag ReviewOps.app into Applications (previous release).`,
  cli: `# Install optional CLI symlink from inside ACRev Onboarding, or:
mkdir -p ~/.local/bin
ln -s /Applications/ACRev.app/Contents/Resources/bin/acrev ~/.local/bin/acrev

# With the demo engine running, try a fixture from a local caller:
acrev --demo review https://github.com/acme/payments-service/pull/412 --source rex --wait --json

# Or expose tools to a trusted local MCP client over stdio:
acrev mcp-serve`,
};

document.querySelectorAll('.install-tab').forEach((tab) => {
  tab.addEventListener('click', () => {
    document.querySelectorAll('.install-tab').forEach((t) => t.classList.remove('active'));
    tab.classList.add('active');
    document.getElementById('installCode').textContent = installSnippets[tab.dataset.install];
  });
});

document.getElementById('copyInstallBtn')?.addEventListener('click', async (e) => {
  const text = document.getElementById('installCode').textContent;
  await navigator.clipboard.writeText(text);
  e.target.textContent = 'Copied!';
  setTimeout(() => (e.target.textContent = 'Copy'), 1600);
});
