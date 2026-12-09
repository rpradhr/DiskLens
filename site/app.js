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
    { name: 'Developer', path: '~/Library/Developer', size: '64.2 GB', pct: 0.35, colorVar: '--wb-accent', note: 'Xcode DerivedData, Simulators' },
    { name: 'Movies & Renders', path: '~/Movies', size: '48.8 GB', pct: 0.26, colorVar: '--wb-secondary', note: '4K ProRes exports, project media' },
    { name: 'Local AI Models', path: '~/.ollama/models', size: '34.5 GB', pct: 0.19, colorVar: '--wb-reclaim', note: 'Quantized weights, safe to prune' },
    { name: 'Documents', path: '~/Documents', size: '21.7 GB', pct: 0.12, colorVar: '--wb-waste', note: 'Indexed by PDFKit and NLEmbedding' },
    { name: 'Downloads', path: '~/Downloads', size: '15.4 GB', pct: 0.08, colorVar: '--wb-accent', note: 'Installers, archives, receipts' }
  ];

  const sunburst = document.getElementById('wb-sunburst');
  const folderList = document.getElementById('wb-folder-list');
  const centerSize = document.getElementById('wb-center-size');
  const centerName = document.getElementById('wb-center-name');
  let selectedFolderIndex = 0;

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
    if (!sunburst || !folderList) return;
    sunburst.innerHTML = '';
    folderList.innerHTML = '';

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
      path.addEventListener('click', () => selectFolder(idx));
      sunburst.appendChild(path);

      // Outer sub-ring accent
      const subPath = document.createElementNS('http://www.w3.org/2000/svg', 'path');
      subPath.setAttribute('d', describeArc(160, 160, 146, 154, cursor + 0.02, cursor + span * 0.65));
      subPath.setAttribute('fill', `var(${f.colorVar})`);
      subPath.setAttribute('fill-opacity', isSelected ? '0.55' : '0.28');
      sunburst.appendChild(subPath);

      cursor += span;

      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = 'wb-folder-row';
      btn.setAttribute('role', 'radio');
      btn.setAttribute('aria-checked', String(isSelected));
      btn.innerHTML = `
        <span class="wb-dot" style="background: var(${f.colorVar})"></span>
        <span class="wb-folder-meta">
          <strong>${f.name}</strong>
          <span>${f.path} · ${f.note}</span>
        </span>
        <span class="wb-folder-size">${f.size}</span>
      `;
      btn.addEventListener('click', () => selectFolder(idx));
      folderList.appendChild(btn);
    });

    const active = folders[selectedFolderIndex];
    if (centerSize && centerName && active) {
      centerSize.textContent = active.size;
      centerName.textContent = active.name;
    }
  }

  function selectFolder(idx) {
    selectedFolderIndex = idx;
    renderSpaceMap();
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
    qfInput.addEventListener('input', (e) => renderQuickFind(e.target.value));
  }

  document.querySelectorAll('[data-qf-query]').forEach((btn) => {
    btn.addEventListener('click', () => {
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
  tabButtons.forEach((btn) => {
    btn.addEventListener('click', () => {
      const target = btn.getAttribute('data-wb-tab');
      tabButtons.forEach((b) => b.setAttribute('aria-selected', String(b === btn)));
      document.querySelectorAll('.workbench-panel').forEach((panel) => {
        panel.hidden = panel.id !== `panel-${target}`;
      });
    });
  });

  // Theme switcher in workbench
  const workbench = document.getElementById('workbench');
  const themeSelect = document.getElementById('wb-theme-select');
  if (workbench && themeSelect) {
    themeSelect.addEventListener('change', (e) => {
      workbench.setAttribute('data-wb-theme', e.target.value);
    });
  }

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
        await navigator.clipboard.writeText('shasum -a 256 DiskLens-1.3.0.dmg');
        copyBtn.textContent = 'Copied';
        setTimeout(() => {
          copyBtn.textContent = 'Copy command';
        }, 1800);
      } catch {
        copyBtn.textContent = 'Copy failed';
      }
    });
  }

  renderSpaceMap();
  renderQuickFind('all');
})();
