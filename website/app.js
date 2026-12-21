// ReviewOPS Interactive Landing Page Script

// 1. Live 60fps HTML5 Canvas Merge Radar (matching the native SwiftUI Merge Radar)
(function initMergeRadarCanvas() {
  const canvas = document.getElementById('mergeRadarCanvas');
  if (!canvas) return;
  const ctx = canvas.getContext('2d');
  const dpr = Math.min(window.devicePixelRatio || 1, 2);
  const W = 540;
  const H = 330;
  canvas.width = W * dpr;
  canvas.height = H * dpr;
  ctx.scale(dpr, dpr);

  const rails = [
    { label: 'SEC', y: 0.14, color: '#00C2FF', speed: 0.45 },
    { label: 'COR', y: 0.28, color: '#22E59B', speed: 0.34 },
    { label: 'REL', y: 0.42, color: '#00C2FF', speed: 0.52 },
    { label: 'CONC', y: 0.57, color: '#FFA23A', speed: 0.38 },
    { label: 'DB', y: 0.72, color: '#22E59B', speed: 0.31 },
    { label: 'TEST', y: 0.86, color: '#22E59B', speed: 0.40 },
  ];

  const core = { x: W * 0.52, y: H * 0.50 };
  const merge = { x: W * 0.86, y: H * 0.50 };

  function draw(now) {
    const t = now * 0.001;
    ctx.clearRect(0, 0, W, H);

    // Subtle technical micro-grid
    ctx.strokeStyle = 'rgba(255,255,255,0.035)';
    ctx.lineWidth = 1;
    for (let gx = 20; gx < W; gx += 28) {
      ctx.beginPath();
      ctx.moveTo(gx, 0);
      ctx.lineTo(gx, H);
      ctx.stroke();
    }

    // Core radial glow
    const glow = ctx.createRadialGradient(core.x, core.y, 10, core.x, core.y, 115);
    glow.addColorStop(0, 'rgba(0,194,255,0.24)');
    glow.addColorStop(1, 'rgba(0,194,255,0)');
    ctx.fillStyle = glow;
    ctx.beginPath();
    ctx.arc(core.x, core.y, 115, 0, Math.PI * 2);
    ctx.fill();

    // Expanding sonar pulse ring
    const p = (t * 0.42) % 1;
    const pulseR = 26 + p * 82;
    ctx.strokeStyle = `rgba(0, 194, 255, ${(1 - p) * 0.34})`;
    ctx.lineWidth = 1.4;
    ctx.beginPath();
    ctx.arc(core.x, core.y, pulseR, 0, Math.PI * 2);
    ctx.stroke();

    // 6 incoming Git branch curves + flowing packets
    rails.forEach((rail, idx) => {
      const start = { x: 24, y: H * rail.y };
      const c1 = { x: W * 0.28, y: start.y };
      const c2 = { x: W * 0.34, y: core.y };

      ctx.strokeStyle = rail.color + '66';
      ctx.lineWidth = 1.8;
      ctx.beginPath();
      ctx.moveTo(start.x, start.y);
      ctx.bezierCurveTo(c1.x, c1.y, c2.x, c2.y, core.x, core.y);
      ctx.stroke();

      // Source commit node & label
      ctx.fillStyle = rail.color;
      ctx.beginPath();
      ctx.arc(start.x, start.y, 4.5, 0, Math.PI * 2);
      ctx.fill();
      ctx.fillStyle = 'rgba(244,247,251,0.85)';
      ctx.font = '700 10.5px ui-monospace, SFMono-Regular, Menlo, monospace';
      ctx.fillText(rail.label, start.x + 12, start.y + 3.5);

      // Animated data packet
      const u = (t * rail.speed + idx * 0.17) % 1;
      const inv = 1 - u;
      const px = inv ** 3 * start.x + 3 * inv ** 2 * u * c1.x + 3 * inv * u ** 2 * c2.x + u ** 3 * core.x;
      const py = inv ** 3 * start.y + 3 * inv ** 2 * u * c1.y + 3 * inv * u ** 2 * c2.y + u ** 3 * core.y;
      ctx.fillStyle = rail.color;
      ctx.beginPath();
      ctx.arc(px, py, 4, 0, Math.PI * 2);
      ctx.fill();
    });

    // Main consensus spine -> Merge Diamond
    const spineGrad = ctx.createLinearGradient(core.x, core.y, merge.x, merge.y);
    spineGrad.addColorStop(0, '#00C2FF');
    spineGrad.addColorStop(1, '#22E59B');
    ctx.strokeStyle = spineGrad;
    ctx.lineWidth = 3;
    ctx.beginPath();
    ctx.moveTo(core.x, core.y);
    ctx.lineTo(merge.x, merge.y);
    ctx.stroke();

    // Consensus packet along spine
    const mu = (t * 0.6) % 1;
    const mx = core.x + (merge.x - core.x) * mu;
    ctx.fillStyle = '#22E59B';
    ctx.beginPath();
    ctx.arc(mx, core.y, 4.5, 0, Math.PI * 2);
    ctx.fill();

    // Central Agent Visor Pill
    const pw = 72, ph = 52, pr = 14;
    const rx = core.x - pw / 2, ry = core.y - ph / 2;
    ctx.fillStyle = '#0a1426';
    ctx.strokeStyle = '#00C2FF';
    ctx.lineWidth = 2;
    ctx.beginPath();
    ctx.roundRect(rx, ry, pw, ph, pr);
    ctx.fill();
    ctx.stroke();

    ctx.fillStyle = '#00C2FF';
    ctx.font = '700 20px ui-monospace, SFMono-Regular, Menlo, monospace';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText('⟨✓⟩', core.x, core.y + 1);

    // Emerald Merge Commit Diamond
    const d = 24;
    ctx.fillStyle = 'rgba(34,229,155,0.22)';
    ctx.strokeStyle = '#22E59B';
    ctx.lineWidth = 2.2;
    ctx.beginPath();
    ctx.moveTo(merge.x, merge.y - d);
    ctx.lineTo(merge.x + d, merge.y);
    ctx.lineTo(merge.x, merge.y + d);
    ctx.lineTo(merge.x - d, merge.y);
    ctx.closePath();
    ctx.fill();
    ctx.stroke();

    ctx.fillStyle = '#22E59B';
    ctx.font = '700 18px -apple-system, sans-serif';
    ctx.fillText('✓', merge.x, merge.y + 1);
    ctx.font = '700 10px ui-monospace, SFMono-Regular, Menlo, monospace';
    ctx.fillText('MERGE', merge.x, merge.y + d + 16);
    ctx.textAlign = 'left';
    ctx.textBaseline = 'alphabetic';

    requestAnimationFrame(draw);
  }
  requestAnimationFrame(draw);
})();

// 2. Interactive Screenshot Tabs & Live PR Simulation
const screens = {
  'merge-radar': {
    src: 'assets/screen-merge-radar.png',
    title: 'Merge Radar — Live Review Activity, 5-Stage Pipeline Rail & Triage Board',
    desc: 'Monitor Needs Attention, Ready to Ship, and In-Flight reviews across GitHub, GitLab, and local repositories.',
  },
  'diff-evidence': {
    src: 'assets/screen-diff-evidence.png',
    title: '4-Column Native AppKit Diff Viewer & Verified Evidence Cards',
    desc: 'Inspect syntax-highlighted side-by-side diffs with inline findings verified against real changed lines before approving publication.',
  },
  'agent-studio': {
    src: 'assets/screen-agent-studio.png',
    title: 'Agent Studio — 12 Specialists, Custom SKILL.md & Dynamic Repo Context',
    desc: 'Assign any agent harness or model per specialist, create reusable custom skills, and generate repo-tailored AGENTS.md & SKILL.md files.',
  },
  'github-oauth': {
    src: 'assets/screen-github-oauth.png',
    title: '1-Click GitHub Browser OAuth (Device Flow) & Local Ollama Discovery',
    desc: 'Connect GitHub with zero backend server, reuse gh CLI auth, or run reviews on your Mac with a local Ollama model.',
  },
  'walkthrough-gif': {
    src: 'assets/reviewops-demo.gif',
    title: 'Animated Product Walkthrough — End-to-End Local Review Workflow',
    desc: 'From Merge Radar to verified findings, specialist skill customization, and 1-click GitHub OAuth sign-in.',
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
    'Risk-Adaptive Router matched payment + auth paths -> Selected Security, Correctness, Database, Testing (67% token savings)',
    'Running 4 specialists concurrently via Local Ollama (qwen2.5-coder:14b) & Antigravity CLI (agy)...',
    'Evidence Judge verified 2 findings directly in WebhookHandler.swift:64, deduplicated 1 overlap',
    'Ready in Reviews — awaiting explicit Human Approval before any sanitized comment leaves your Mac.',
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
    btn.textContent = f.path;
    btn.addEventListener('click', () => {
      if (selectedFiles.has(f.path)) {
        if (selectedFiles.size > 1) selectedFiles.delete(f.path);
      } else {
        selectedFiles.add(f.path);
      }
      renderRouter();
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
  const saved = Math.max(0, Math.round(((12 - activeRoles.size) / 12) * 100));
  document.getElementById('savingsPct').textContent = `${saved}% saved`;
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
  source: `git clone https://github.com/ntmspavan/ReviewOPS.git
cd ReviewOPS
make doctor && make build && make run`,
  dmg: `# Run in a new download directory
curl -fLO https://github.com/ntmspavan/ReviewOPS/releases/download/v1.0.1/ReviewOps-1.0.1-arm64.dmg
curl -fLO https://github.com/ntmspavan/ReviewOPS/releases/download/v1.0.1/ReviewOps-1.0.1-arm64.dmg.sha256
shasum -a 256 -c ReviewOps-1.0.1-arm64.dmg.sha256 && open ReviewOps-1.0.1-arm64.dmg
# Drag ReviewOps.app into Applications.`,
  cli: `# Install optional CLI symlink from inside ReviewOPS Onboarding, or:
mkdir -p ~/.local/bin
ln -s /Applications/ReviewOps.app/Contents/Resources/bin/reviewops ~/.local/bin/reviewops

# With the demo engine running, try a fixture from a local caller:
reviewops --demo review https://github.com/acme/payments-service/pull/412 --source rex --wait --json

# Or expose tools to a trusted local MCP client over stdio:
reviewops mcp-serve`,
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
