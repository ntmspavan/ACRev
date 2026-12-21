// Replay the two failure points from Tests/Fixtures/refund-retry/check.py in memory.
const fix = document.getElementById('fix');
const faultChoices = document.querySelectorAll('[data-fault]');
let fault = 'after';
let fixed = false;

function replayRefund() {
  const paid = new Set();
  const first = fixed ? 'rf_42' : 'key A';
  const retry = fixed ? 'rf_42' : 'key B';
  if (fault === 'after') paid.add(first);
  const duplicate = paid.has(retry);
  paid.add(retry);
  const total = paid.size * 80;
  const mismatch = total > 80;
  const show = (id, value) => { document.getElementById(id).textContent = value; };
  faultChoices.forEach(button => button.setAttribute('aria-pressed', String(button.dataset.fault === fault)));
  fix.setAttribute('aria-pressed', String(fixed));
  fix.textContent = fixed ? 'Show original' : 'Reuse refund ID →';
  show('operator', fixed ? 'refund.id' : 'str(uuid4())');
  show('first-key', first);
  show('next-key', retry);
  show('first-result', fault === 'after' ? '$80 paid · reply lost' : 'No payout · timeout');
  show('retry-result', duplicate ? 'Receipt returned' : mismatch ? '$80 paid again' : '$80 paid');
  show('actual', '$' + total);
  show('excess', '$' + (total - 80));
  for (const id of ['boundary', 'overpaid']) document.getElementById(id).classList.toggle('mismatch', mismatch);
  show('change-note', fixed ? 'Same ID on both attempts' : 'New key on every attempt');
  if (fault === 'before') {
    show('finding-title', 'The retry works when nothing was paid.');
    show('finding-body', 'The first request never reaches the gateway. Only the retry pays out. Now try losing the reply after payout.');
  } else if (fixed) {
    show('finding-title', 'Two attempts. One $80 payout.');
    show('finding-body', 'The gateway recognizes the same refund ID and returns the original receipt. Another partial refund gets its own ID.');
  } else {
    show('finding-title', 'One $80 refund. Two payouts.');
    show('finding-body', 'The gateway pays out, but its reply gets lost. The retry uses a new key, so the gateway pays again.');
  }
}
fix.addEventListener('click', () => { fixed = !fixed; replayRefund(); });
faultChoices.forEach(button => button.addEventListener('click', () => {
  fault = button.dataset.fault;
  replayRefund();
}));
replayRefund();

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
