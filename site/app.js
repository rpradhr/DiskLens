(() => {
  const header = document.getElementById('site-header');
  if (header && !CSS.supports('(animation-timeline: scroll()) and (animation-range: 0% 100%)')) {
    const onScroll = () => {
      header.classList.toggle('is-scrolled', window.scrollY > 24);
    };
    window.addEventListener('scroll', onScroll, { passive: true });
    onScroll();
  }

  // Synthetic generic sample data (zero personal paths)
  const folders = [
    {
      name: 'Developer',
      path: '~/Library/Developer',
      physicalGb: 64.2,
      logicalGb: 68.7,
      pct: 0.35,
      colorVar: '--wb-accent',
      kind: 'Folder · 42,180 items',
      safeLabel: 'Safe caches inside',
      analogy: '≈ 3 hrs of 4K ProRes',
      note: 'Xcode DerivedData, CoreSimulator runtimes, and local build artifacts.',
      staged: false
    },
    {
      name: 'Movies & Renders',
      path: '~/Movies',
      physicalGb: 48.8,
      logicalGb: 51.4,
      pct: 0.26,
      colorVar: '--wb-secondary',
      kind: 'Folder · 1,240 items',
      safeLabel: 'Review media',
      analogy: '≈ 2.3 hrs of 4K ProRes',
      note: '4K ProRes exports and intermediate render caches.',
      staged: false
    },
    {
      name: 'Local AI Models',
      path: '~/.ollama/models',
      physicalGb: 34.5,
      logicalGb: 34.5,
      pct: 0.19,
      colorVar: '--wb-reclaim',
      kind: 'AI Weights · 14 items',
      safeLabel: 'Regenerable weights',
      analogy: '≈ 9,800 iPhone photos',
      note: 'Quantized local model weights; re-pull anytime from registry.',
      staged: true
    },
    {
      name: 'Documents',
      path: '~/Documents',
      physicalGb: 21.7,
      logicalGb: 23.1,
      pct: 0.12,
      colorVar: '--wb-waste',
      kind: 'Folder · 8,420 items',
      safeLabel: 'Keep personal docs',
      analogy: '≈ 6,200 iPhone photos',
      note: 'Indexed locally by PDFKit, Vision OCR, and NLEmbedding.',
      staged: false
    },
    {
      name: 'Downloads',
      path: '~/Downloads',
      physicalGb: 15.4,
      logicalGb: 16.0,
      pct: 0.08,
      colorVar: '--wb-accent',
      kind: 'Installers · 186 items',
      safeLabel: 'Safe to purge',
      analogy: '≈ 4,400 iPhone photos',
      note: 'Old .dmg installers, archives, and temporary exports.',
      staged: true
    }
  ];

  const drives = [
    {
      name: 'Macintosh HD',
      meta: 'APPLE SSD AP1024Z · Apple Fabric · APFS',
      health: '96/100',
      usedPct: 58,
      purgePct: 6,
      freeText: '312.4 GB free',
      totalText: '1 TB',
      badge: 'SMART Verified · TRIM On',
      detail: 'Node: /dev/disk3s1s1 · Block: 4096 B · SMART: Verified · TRIM: On · FileVault: On · Healthy 31% headroom'
    },
    {
      name: 'Studio NVMe 2TB',
      meta: 'Thunderbolt 4 SSD · APFS (Case-sensitive)',
      health: '99/100',
      usedPct: 34,
      purgePct: 2,
      freeText: '1.28 TB free',
      totalText: '2 TB',
      badge: 'SMART Verified · Thunderbolt 4',
      detail: 'Node: /dev/disk5s1 · Block: 4096 B · SMART: Verified · TRIM: On · External Thunderbolt · 64% headroom'
    }
  ];

  const sunburst = document.getElementById('wb-sunburst');
  const inspectorEl = document.getElementById('wb-inspector');
  const filmstripEl = document.getElementById('wb-filmstrip');
  const centerSize = document.getElementById('wb-center-size');
  const centerName = document.getElementById('wb-center-name');
  const crumbDrive = document.getElementById('wb-crumb-drive');
  const crumbFolder = document.getElementById('wb-crumb-folder');
  const spaceHealthBadge = document.getElementById('wb-space-health');
  const collectorText = document.getElementById('wb-collector-text');
  const sidebarDrivesEl = document.getElementById('wb-sidebar-drives');
  const drivesStrip = document.getElementById('wb-drives-strip');
  const driveDetail = document.getElementById('wb-drive-detail');

  let selectedFolderIndex = 0;
  let selectedDriveIdx = 0;
  let sizeMode = 'physical';

  function formatGb(folder) {
    const val = sizeMode === 'logical' ? folder.logicalGb : folder.physicalGb;
    return `${val.toFixed(1)} GB`;
  }

  function updateCollectorPill() {
    if (!collectorText) return;
    const staged = folders.filter((f) => f.staged);
    if (staged.length === 0) {
      collectorText.textContent = 'Collector (0)';
      return;
    }
    const total = staged.reduce((acc, f) => acc + (sizeMode === 'logical' ? f.logicalGb : f.physicalGb), 0);
    collectorText.textContent = `Reclaim ${total.toFixed(1)} GB (${staged.length})`;
  }

  function toggleStage(idx) {
    const f = folders[idx];
    if (!f) return;
    f.staged = !f.staged;
    selectedFolderIndex = idx;
    updateCollectorPill();
    renderSpaceMap();
  }

  function polarToCartesian(cx, cy, r, angleRad) {
    return {
      x: cx + r * Math.cos(angleRad),
      y: cy + r * Math.sin(angleRad)
    };
  }

  function describeArc(cx, cy, rIn, rOut, startAngle, endAngle) {
    const p1 = polarToCartesian(cx, cy, rOut, startAngle);
    const p2 = polarToCartesian(cx, cy, rOut, endAngle);
    const p3 = polarToCartesian(cx, cy, rIn, endAngle);
    const p4 = polarToCartesian(cx, cy, rIn, startAngle);
    const largeArc = endAngle - startAngle > Math.PI ? 1 : 0;
    return [
      `M ${p1.x.toFixed(2)} ${p1.y.toFixed(2)}`,
      `A ${rOut} ${rOut} 0 ${largeArc} 1 ${p2.x.toFixed(2)} ${p2.y.toFixed(2)}`,
      `L ${p3.x.toFixed(2)} ${p3.y.toFixed(2)}`,
      `A ${rIn} ${rIn} 0 ${largeArc} 0 ${p4.x.toFixed(2)} ${p4.y.toFixed(2)}`,
      'Z'
    ].join(' ');
  }

  function renderSpaceMap() {
    if (!sunburst) return;
    sunburst.innerHTML = '';

    let cursor = -Math.PI / 2;
    folders.forEach((f, idx) => {
      const span = f.pct * Math.PI * 2;
      const isSelected = idx === selectedFolderIndex;
      const rOut = isSelected ? 142 : 132;
      const path = document.createElementNS('http://www.w3.org/2000/svg', 'path');
      path.setAttribute('d', describeArc(160, 160, 68, rOut, cursor + 0.015, cursor + span - 0.015));
      path.setAttribute('fill', `var(${f.colorVar})`);
      path.setAttribute('fill-opacity', isSelected ? '0.96' : '0.68');
      path.setAttribute('class', 'sunburst-arc');
      path.addEventListener('click', () => {
        pauseTour();
        selectFolder(idx);
      });
      sunburst.appendChild(path);

      const subPath = document.createElementNS('http://www.w3.org/2000/svg', 'path');
      subPath.setAttribute('d', describeArc(160, 160, 146, 154, cursor + 0.02, cursor + span * 0.65));
      subPath.setAttribute('fill', `var(${f.colorVar})`);
      subPath.setAttribute('fill-opacity', isSelected ? '0.55' : '0.28');
      sunburst.appendChild(subPath);

      cursor += span;
    });

    const active = folders[selectedFolderIndex];
    if (centerSize && centerName && active) {
      centerSize.textContent = formatGb(active);
      centerName.textContent = active.name;
    }
    if (crumbFolder && active) {
      crumbFolder.textContent = active.name;
    }

    if (inspectorEl && active) {
      inspectorEl.innerHTML = `
        <div class="wb-ins-badges">
          <span class="wb-ins-kind">${active.kind}</span>
          <span class="wb-ins-safe">${active.safeLabel}</span>
        </div>
        <div class="wb-ins-title">${active.name}</div>
        <div class="wb-ins-path">${active.path}</div>
        <div class="wb-ins-metrics">
          <span class="wb-ins-size">${formatGb(active)}</span>
          <span class="wb-ins-analogy">${active.analogy} (${sizeMode === 'logical' ? 'Logical' : 'Physical'})</span>
        </div>
        <div class="wb-ins-note">${active.note}</div>
        <div class="wb-ins-actions">
          <button type="button" class="wb-stage-primary ${active.staged ? 'is-staged' : ''}" id="wb-ins-stage-btn">
            ${active.staged ? '✓ Staged in Collector' : 'Stage for Trash'}
          </button>
        </div>
      `;
      const insBtn = document.getElementById('wb-ins-stage-btn');
      if (insBtn) {
        insBtn.addEventListener('click', () => {
          pauseTour();
          toggleStage(selectedFolderIndex);
        });
      }
    }

    if (filmstripEl) {
      filmstripEl.innerHTML = '';
      folders.forEach((f, idx) => {
        const isSel = idx === selectedFolderIndex;
        const card = document.createElement('div');
        card.className = 'wb-film-card';
        card.setAttribute('role', 'radio');
        card.setAttribute('aria-checked', String(isSel));
        card.tabIndex = 0;
        card.innerHTML = `
          <div class="wb-film-thumb">
            <span class="wb-dot" style="background: var(${f.colorVar})"></span>
            <span>${Math.round(f.pct * 100)}%</span>
          </div>
          <div class="wb-film-title">${f.name}</div>
          <div class="wb-film-sub">${formatGb(f)} · ${f.path}</div>
          <button type="button" class="wb-film-stage-btn ${f.staged ? 'is-staged' : ''}">
            ${f.staged ? '✓ Staged' : '+ Stage'}
          </button>
        `;
        card.addEventListener('click', () => {
          pauseTour();
          selectFolder(idx);
        });
        card.addEventListener('keydown', (e) => {
          if (e.key === 'Enter' || e.key === ' ') {
            e.preventDefault();
            pauseTour();
            selectFolder(idx);
          }
        });
        const stageBtn = card.querySelector('.wb-film-stage-btn');
        if (stageBtn) {
          stageBtn.addEventListener('click', (e) => {
            e.stopPropagation();
            pauseTour();
            toggleStage(idx);
          });
        }
        filmstripEl.appendChild(card);
      });
    }
  }

  function selectFolder(idx) {
    selectedFolderIndex = idx;
    renderSpaceMap();
  }

  function renderDrives() {
    const activeDrive = drives[selectedDriveIdx];
    if (crumbDrive && activeDrive) crumbDrive.textContent = activeDrive.name;
    if (spaceHealthBadge && activeDrive) spaceHealthBadge.textContent = activeDrive.badge;

    if (sidebarDrivesEl) {
      sidebarDrivesEl.innerHTML = '';
      drives.forEach((d, idx) => {
        const isSel = idx === selectedDriveIdx;
        const btn = document.createElement('button');
        btn.type = 'button';
        btn.className = 'wb-drive-mini';
        btn.setAttribute('role', 'radio');
        btn.setAttribute('aria-checked', String(isSel));
        btn.innerHTML = `
          <div class="wb-drive-mini-top">
            <span>${d.name}</span>
            <span class="wb-drive-mini-score">${d.health}</span>
          </div>
          <div class="wb-drive-mini-bar" aria-hidden="true">
            <div class="wb-drive-mini-fill" style="width:${d.usedPct}%"></div>
          </div>
          <div class="wb-drive-mini-sub">
            <span>${d.freeText}</span>
            <span>${d.totalText}</span>
          </div>
        `;
        btn.addEventListener('click', () => {
          pauseTour();
          selectedDriveIdx = idx;
          renderDrives();
        });
        sidebarDrivesEl.appendChild(btn);
      });
    }

    if (drivesStrip && driveDetail) {
      drivesStrip.innerHTML = '';
      drives.forEach((d, idx) => {
        const isSel = idx === selectedDriveIdx;
        const btn = document.createElement('button');
        btn.type = 'button';
        btn.className = 'drive-card';
        btn.setAttribute('role', 'radio');
        btn.setAttribute('aria-checked', String(isSel));
        btn.innerHTML = `
          <div class="drive-card-top">
            <div class="drive-card-title">
              <strong>${d.name}</strong>
              <span>${d.meta}</span>
            </div>
            <span class="drive-health-pill">${d.health}</span>
          </div>
          <div class="drive-meter" aria-hidden="true">
            <span class="drive-meter-used" style="width:${d.usedPct}%"></span>
            <span class="drive-meter-purge" style="width:${d.purgePct}%"></span>
          </div>
          <div class="drive-card-top">
            <span>${d.freeText} of ${d.totalText}</span>
            <span>${d.usedPct + d.purgePct}% allocated</span>
          </div>
        `;
        btn.addEventListener('click', () => {
          pauseTour();
          selectedDriveIdx = idx;
          renderDrives();
        });
        drivesStrip.appendChild(btn);
      });
      driveDetail.innerHTML = `<strong>${activeDrive.name} diagnostics</strong><span>${activeDrive.detail}</span>`;
    }
  }

  // Quick Find sample items
  const sampleFiles = [
    {
      name: 'Q4-Hardware-Lease.pdf',
      dir: '~/Documents/Finance',
      size: '8.4 MB',
      reason: 'PDF Text',
      tags: ['kind:pdf', 'invoice', 'lease'],
      snippet: '...quarterly invoice statement and workstation lease renewal terms...'
    },
    {
      name: 'Boarding-Pass-SFO.png',
      dir: '~/Desktop/Travel',
      size: '1.9 MB',
      reason: 'OCR Text',
      tags: ['ocr', 'boarding', 'flight'],
      snippet: 'BOARDING PASS · GATE B14 · SEAT 11A · SAN FRANCISCO'
    },
    {
      name: 'APFS-Architecture-Brief.pdf',
      dir: '~/Documents/Specs',
      size: '6.2 MB',
      reason: 'Semantic',
      tags: ['kind:pdf', 'apfs', 'invoice'],
      snippet: '...Copy-on-Write extent descriptors and local snapshot pruning...'
    },
    {
      name: 'Tax-Summary-2026.md',
      dir: '~/Documents/Taxes',
      size: '48 KB',
      reason: 'Full Text',
      tags: ['invoice', 'tax'],
      snippet: 'Quarterly estimated payments, vendor receipts, and deduction ledger.'
    }
  ];

  const qfInput = document.getElementById('wb-qf-input');
  const qfResults = document.getElementById('wb-qf-results');

  function renderQuickFind(filterText) {
    if (!qfResults) return;
    const q = (filterText || '').trim().toLowerCase();
    const filtered = !q || q === 'all'
      ? sampleFiles
      : sampleFiles.filter((item) =>
          item.name.toLowerCase().includes(q)
          || item.snippet.toLowerCase().includes(q)
          || item.tags.some((t) => t.includes(q) || q.includes(t))
        );

    qfResults.innerHTML = '';
    if (filtered.length === 0) {
      const empty = document.createElement('div');
      empty.className = 'qf-row';
      empty.innerHTML = '<div class="qf-row-main"><strong>No sample match</strong><span>Try kind:pdf, ocr, or invoice</span></div>';
      qfResults.appendChild(empty);
      return;
    }

    filtered.forEach((item) => {
      const row = document.createElement('div');
      row.className = 'qf-row';
      row.innerHTML = `
        <div class="qf-row-main">
          <strong>${item.name}</strong>
          <span>${item.dir}</span>
          <span>${item.snippet}</span>
        </div>
        <div class="qf-row-meta">
          <span class="qf-reason">${item.reason}</span>
          <span>${item.size}</span>
        </div>
      `;
      qfResults.appendChild(row);
    });
  }

  if (qfInput) {
    qfInput.addEventListener('input', (e) => {
      pauseTour();
      renderQuickFind(e.target.value);
    });
  }

  document.querySelectorAll('[data-qf-query]').forEach((btn) => {
    btn.addEventListener('click', () => {
      pauseTour();
      document.querySelectorAll('[data-qf-query]').forEach((b) => b.setAttribute('aria-checked', 'false'));
      btn.setAttribute('aria-checked', 'true');
      const val = btn.getAttribute('data-qf-query') || 'all';
      if (qfInput) qfInput.value = val === 'all' ? '' : val;
      renderQuickFind(val);
    });
  });

  // Duplicates sample groups
  const dupGroups = [
    { name: 'Xcode_16_Simulator.dmg', copies: '3 copies · ~/Downloads & ~/Backups', savings: '7.4 GB reclaimable' },
    { name: 'Product-Launch-4K-Master.mov', copies: '2 copies · ~/Movies & ~/Desktop', savings: '4.0 GB reclaimable' },
    { name: 'Dataset-Snapshot-v2.tar.zst', copies: '2 APFS clones · 0 B extra physical', savings: '0 B (clone)' }
  ];

  const dupContainer = document.getElementById('wb-dup-groups');
  if (dupContainer) {
    dupGroups.forEach((grp) => {
      const row = document.createElement('div');
      row.className = 'dup-row';
      row.innerHTML = `
        <div class="dup-row-left">
          <strong>${grp.name}</strong>
          <span>${grp.copies}</span>
        </div>
        <span class="dup-row-right">${grp.savings}</span>
      `;
      dupContainer.appendChild(row);
    });
  }

  // Workbench tab switching
  const tabButtons = document.querySelectorAll('[data-wb-tab]');
  function activateTab(target) {
    tabButtons.forEach((b) => b.setAttribute('aria-selected', String(b.getAttribute('data-wb-tab') === target)));
    document.querySelectorAll('.workbench-panel').forEach((panel) => {
      panel.hidden = panel.id !== `panel-${target}`;
    });
  }

  tabButtons.forEach((btn) => {
    btn.addEventListener('click', () => {
      pauseTour();
      activateTab(btn.getAttribute('data-wb-tab'));
    });
  });

  document.querySelectorAll('[data-bento-jump]').forEach((card) => {
    card.addEventListener('click', () => {
      pauseTour();
      activateTab(card.getAttribute('data-bento-jump'));
    });
  });

  // Physical / Logical size mode toggle
  document.querySelectorAll('[data-wb-size-mode]').forEach((btn) => {
    btn.addEventListener('click', () => {
      pauseTour();
      sizeMode = btn.getAttribute('data-wb-size-mode') || 'physical';
      document.querySelectorAll('[data-wb-size-mode]').forEach((b) => b.setAttribute('aria-checked', String(b === btn)));
      updateCollectorPill();
      renderSpaceMap();
    });
  });

  // Theme switcher in workbench (7 curated themes)
  const workbench = document.getElementById('workbench');
  const themeSelect = document.getElementById('wb-theme-select');
  if (workbench && themeSelect) {
    themeSelect.addEventListener('change', (e) => {
      pauseTour();
      workbench.setAttribute('data-wb-theme', e.target.value);
    });
  }

  // Scrollability fade fallback for horizontal filmstrip when scroll-driven animations aren't supported
  if (filmstripEl && !CSS.supports('animation-timeline', 'scroll()')) {
    const first = filmstripEl.firstElementChild;
    const last = filmstripEl.lastElementChild;
    if (first && last && 'IntersectionObserver' in window) {
      const observer = new IntersectionObserver((entries) => {
        for (const { target, intersectionRatio } of entries) {
          if (target === first) filmstripEl.classList.toggle('more-start', intersectionRatio < 1);
          if (target === last) filmstripEl.classList.toggle('more-end', intersectionRatio < 1);
        }
      }, { root: filmstripEl, threshold: 1, rootMargin: '1px' });
      observer.observe(first);
      observer.observe(last);
    }
  }

  // Looping Pauseable Product-in-Action Demo Tour (starts on UX 4 Space Map)
  const tourToggleBtn = document.getElementById('tour-toggle-btn');
  const tourProgressFill = document.getElementById('tour-progress-fill');
  const bentoCards = document.querySelectorAll('.bento-card');
  const prefersReducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches;

  const tourScenes = [
    {
      tab: 'space-map',
      onEnter: () => selectFolder(0)
    },
    {
      tab: 'space-map',
      onEnter: () => selectFolder(2)
    },
    {
      tab: 'quick-find',
      onEnter: () => {
        if (qfInput) qfInput.value = 'boarding';
        renderQuickFind('boarding');
      }
    },
    {
      tab: 'duplicates',
      onEnter: () => {}
    },
    {
      tab: 'pulse',
      onEnter: () => bentoCards.forEach((c, i) => c.classList.toggle('is-spotlight', i === 0))
    }
  ];

  let tourRunning = !prefersReducedMotion;
  let sceneIndex = 0;
  let sceneElapsedMs = 0;
  const sceneDurationMs = 3600;

  function applyScene(idx) {
    const scene = tourScenes[idx];
    if (!scene) return;
    activateTab(scene.tab);
    scene.onEnter();
  }

  function updateTourButton() {
    if (!tourToggleBtn) return;
    tourToggleBtn.textContent = tourRunning ? 'Pause demo' : 'Play demo';
    tourToggleBtn.setAttribute('aria-label', tourRunning ? 'Pause product tour' : 'Play product tour');
  }

  function pauseTour() {
    if (!tourRunning) return;
    tourRunning = false;
    bentoCards.forEach((c) => c.classList.remove('is-spotlight'));
    if (tourProgressFill) tourProgressFill.style.width = '0%';
    updateTourButton();
  }

  function startTour() {
    tourRunning = true;
    sceneElapsedMs = 0;
    applyScene(sceneIndex);
    updateTourButton();
  }

  if (tourToggleBtn) {
    tourToggleBtn.addEventListener('click', () => {
      if (tourRunning) pauseTour();
      else startTour();
    });
    updateTourButton();
  }

  window.setInterval(() => {
    if (!tourRunning) return;
    sceneElapsedMs += 100;
    if (tourProgressFill) {
      tourProgressFill.style.width = `${Math.min(100, (sceneElapsedMs / sceneDurationMs) * 100)}%`;
    }
    if (sceneElapsedMs >= sceneDurationMs) {
      sceneElapsedMs = 0;
      sceneIndex = (sceneIndex + 1) % tourScenes.length;
      applyScene(sceneIndex);
    }
  }, 100);

  // APFS comparison toggle
  const apfsData = {
    disklens: {
      physVal: '184.6 GB',
      physW: '68%',
      cloneVal: '14.2 GB saved',
      cloneW: '24%',
      snapVal: '28.4 GB reclaimable',
      snapW: '38%',
      caption: 'True physical allocation reconciled against macOS Disk Utility.'
    },
    naive: {
      physVal: '198.8 GB (inflated)',
      physW: '86%',
      cloneVal: '0 B (double-counted)',
      cloneW: '4%',
      snapVal: 'Hidden in System Data',
      snapW: '10%',
      caption: 'POSIX du counts APFS clones twice and misses local snapshots.'
    }
  };

  document.querySelectorAll('[data-apfs-mode]').forEach((btn) => {
    btn.addEventListener('click', () => {
      const mode = btn.getAttribute('data-apfs-mode');
      const d = apfsData[mode];
      if (!d) return;
      document.querySelectorAll('[data-apfs-mode]').forEach((b) => b.setAttribute('aria-checked', String(b === btn)));
      document.getElementById('apfs-phys-val').textContent = d.physVal;
      document.getElementById('apfs-phys-bar').style.width = d.physW;
      document.getElementById('apfs-clone-val').textContent = d.cloneVal;
      document.getElementById('apfs-clone-bar').style.width = d.cloneW;
      document.getElementById('apfs-snap-val').textContent = d.snapVal;
      document.getElementById('apfs-snap-bar').style.width = d.snapW;
      document.getElementById('apfs-caption').textContent = d.caption;
    });
  });

  // Copy SHA-256 command
  const copyBtn = document.getElementById('copy-sha-btn');
  if (copyBtn) {
    copyBtn.addEventListener('click', async () => {
      try {
        await navigator.clipboard.writeText('shasum -a 256 DiskLens-1.6.0.dmg');
        copyBtn.textContent = 'Copied';
        setTimeout(() => {
          copyBtn.textContent = 'Copy command';
        }, 1800);
      } catch {
        copyBtn.textContent = 'Copy failed';
      }
    });
  }

  updateCollectorPill();
  renderDrives();
  renderSpaceMap();
  renderQuickFind('all');
})();
