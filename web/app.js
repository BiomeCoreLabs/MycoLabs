// MycoLabs macOS Workstation Web App Core Logic
const defaultState = {
  activeTab: 'dashboard',
  selectedPhaseFilter: 'all',
  stealthMode: false,
  language: 'nl',
  telemetry: {
    tempC: 23.4,
    humidityPct: 91.5,
    hasActiveSensor: true,
    lastUpdate: 'zojuist'
  },
  relays: {
    humidifier: true,
    exhaustFan: false,
    heater: true,
    lights: true
  },
  projects: [
    {
      id: 'batch-01',
      strain: 'Golden Teacher',
      species: 'Psilocybe cubensis',
      phase: 'Fruiting',
      progress: 78,
      daysActive: 16,
      substrate: 'CVG (100% Coco/Verm)',
      tempTarget: '23.5°C',
      humidityTarget: '92%'
    },
    {
      id: 'batch-02',
      strain: 'Lion\'s Mane (Hericium)',
      species: 'Hericium erinaceus',
      phase: 'Bulk',
      progress: 54,
      daysActive: 11,
      substrate: 'Hardwood Sawdust + Bran',
      tempTarget: '21.0°C',
      humidityTarget: '88%'
    },
    {
      id: 'batch-03',
      strain: 'Jack Frost Iso #4',
      species: 'Psilocybe cubensis',
      phase: 'Grain Spawn',
      progress: 92,
      daysActive: 19,
      substrate: 'Whole Organic Oats',
      tempTarget: '24.0°C',
      humidityTarget: '75%'
    },
    {
      id: 'batch-04',
      strain: 'Blue Oyster (HK35)',
      species: 'Pleurotus ostreatus',
      phase: 'Liquid Culture',
      progress: 100,
      daysActive: 8,
      substrate: '4% Light Malt Extract',
      tempTarget: '22.0°C',
      humidityTarget: '70%'
    }
  ],
  cultures: [
    { id: 'cult-01', name: 'Golden Teacher P1', type: 'Agar', generation: 'P1', date: '2025-02-10', viability: 98 },
    { id: 'cult-02', name: 'Jack Frost Iso #4', type: 'Liquid Culture', generation: 'LC', date: '2025-02-15', viability: 95 },
    { id: 'cult-03', name: 'Lion\'s Mane Master', type: 'Grain Master', generation: 'G1', date: '2025-01-28', viability: 90 },
    { id: 'cult-04', name: 'Melmak Spore Print', type: 'Spore Print', generation: 'P0', date: '2025-01-12', viability: 100 }
  ],
  stash: [
    { id: 'st-01', strain: 'Golden Teacher', flush: 'Flush #1', dryG: 42.5, wetG: 450, rating: '5' },
    { id: 'st-02', strain: 'Jack Frost', flush: 'Flush #1', dryG: 38.0, wetG: 410, rating: '5' }
  ],
  supplies: [
    { name: 'Coco Coir Bricks (650g)', stock: 8, unit: 'stuks', low: 2 },
    { name: 'Grof Vermiculiet', stock: 18, unit: 'L', low: 5 },
    { name: 'Gips (Landbouwgips)', stock: 850, unit: 'g', low: 200 },
    { name: '90mm Petri Schalen', stock: 24, unit: 'stuks', low: 10 },
    { name: 'Light Malt Extract (LME)', stock: 450, unit: 'g', low: 100 }
  ]
};

// State loader & persistence
let labState = { ...defaultState };
try {
  const saved = localStorage.getItem('mycolabs_mac_app_state');
  if (saved) labState = Object.assign({}, defaultState, JSON.parse(saved));
} catch(e) { console.warn(e); }

function saveLabState() {
  localStorage.setItem('mycolabs_mac_app_state', JSON.stringify(labState));
  updateUI();
}

// Calculate VPD
function calculateVPD(tempC, rhPct) {
  const svp = 0.61078 * Math.exp((17.27 * tempC) / (tempC + 237.3));
  const avp = svp * (rhPct / 100);
  return Math.max(0, svp - avp).toFixed(2);
}

// Tab Switching
function switchTab(tabId) {
  labState.activeTab = tabId;
  document.querySelectorAll('.nav-item').forEach(el => {
    el.classList.toggle('active', el.dataset.tab === tabId);
  });
  document.querySelectorAll('.view-section').forEach(el => {
    el.classList.toggle('active', el.id === 'view-' + tabId);
  });
  
  const titleMap = {
    dashboard: 'Dashboard & Klimaat Cockpit',
    genetics: 'Culturen & Genetica Vault',
    stash: 'Stash & Voorraadbeheer',
    tools: 'Laboratorium Tools & Presets'
  };
  const titleEl = document.getElementById('toolbar-active-title');
  if (titleEl) titleEl.textContent = titleMap[tabId] || 'Werkstation';
  saveLabState();
}

// Phase Filter
function setPhaseFilter(phase) {
  labState.selectedPhaseFilter = phase;
  document.querySelectorAll('.filter-chip').forEach(chip => {
    chip.classList.toggle('active', chip.dataset.phase === phase);
  });
  renderBatches();
}

// Render Batches
function renderBatches() {
  const container = document.getElementById('batches-container');
  if (!container) return;
  
  const filtered = labState.projects.filter(p => {
    if (labState.selectedPhaseFilter === 'all') return true;
    return p.phase.toLowerCase().includes(labState.selectedPhaseFilter.toLowerCase());
  });

  if (filtered.length === 0) {
    container.innerHTML = `
      <div style="grid-column: 1/-1; text-align: center; padding: 40px; color: var(--text-muted); background: var(--bg-card); border-radius: 12px; border: 1px dashed var(--border-lab);">
        <p style="font-size: 14px; font-weight: 600;">Geen actieve batches gevonden in deze fase.</p>
        <button class="btn-primary" style="margin-top: 12px;" onclick="openModal('new-batch-modal')">+ Maak Nieuwe Batch Aan</button>
      </div>`;
    return;
  }

  container.innerHTML = filtered.map(p => {
    const phaseClass = p.phase === 'Grain Spawn' ? 'phase-grain' : (p.phase === 'Bulk' ? 'phase-bulk' : (p.phase === 'Fruiting' ? 'phase-fruit' : 'phase-agar'));
    const strokeDash = Math.round((p.progress / 100) * 163);
    
    return `
      <div class="batch-card" onclick="openBatchDetails('${p.id}')">
        <div class="batch-card-top">
          <div class="colonization-ring-wrapper">
            <div class="ring-wave-ripple"></div>
            <svg width="58" height="58" style="transform: rotate(-90deg);">
              <circle cx="29" cy="29" r="26" stroke="rgba(255,255,255,0.08)" stroke-width="5" fill="none" />
              <circle cx="29" cy="29" r="26" stroke="#3D7EAA" stroke-width="5" fill="none"
                stroke-dasharray="163" stroke-dashoffset="${163 - strokeDash}" stroke-linecap="round" />
            </svg>
            <div class="ring-center-stats">
              <span class="ring-pct">${p.progress}%</span>
              <span class="ring-day">D${p.daysActive}</span>
            </div>
          </div>
          <div class="batch-details">
            <div class="batch-title-row">
              <h3>${p.strain}</h3>
              <span class="phase-pill ${phaseClass}">${p.phase}</span>
            </div>
            <div class="batch-species">${p.species}</div>
            <div class="batch-meta-strip">
              <span class="batch-meta-item">🧪 ${p.substrate}</span>
              <span class="batch-meta-item">🌡️ ${p.tempTarget}</span>
            </div>
          </div>
        </div>
      </div>
    `;
  }).join('');

  // Update counts
  const countBadge = document.getElementById('badge-batch-count');
  if (countBadge) countBadge.textContent = labState.projects.length;
  const statusCounts = document.getElementById('sidebar-status-counts');
  if (statusCounts) statusCounts.textContent = `${labState.projects.length} actieve batches • ${labState.cultures.length} culturen`;
}

// Render Genetics
function renderGenetics() {
  const container = document.getElementById('genetics-cards-container');
  if (!container) return;
  
  container.innerHTML = labState.cultures.map(c => `
    <div class="batch-card">
      <div style="display: flex; justify-content: space-between; align-items: flex-start; margin-bottom: 8px;">
        <h4 style="font-size: 13px; font-weight: 700;">${c.name}</h4>
        <span class="phase-pill phase-bulk">${c.generation}</span>
      </div>
      <div style="font-size: 11px; color: var(--text-secondary); margin-bottom: 10px;">Type: <b>${c.type}</b> • Aangemaakt: ${c.date}</div>
      <div style="display: flex; justify-content: space-between; align-items: center; font-size: 10px; color: var(--text-muted); margin-bottom: 4px;">
        <span>Vitaliteit</span>
        <span>${c.viability}%</span>
      </div>
      <div style="height: 4px; background: rgba(255,255,255,0.08); border-radius: 4px; overflow: hidden;">
        <div style="width: ${c.viability}%; height: 100%; background: var(--accent-green);"></div>
      </div>
    </div>
  `).join('');

  const countBadge = document.getElementById('badge-cult-count');
  if (countBadge) countBadge.textContent = labState.cultures.length;
}

// Render Stash & Stock
function renderStash() {
  const stashContainer = document.getElementById('stash-items-container');
  const suppliesContainer = document.getElementById('supplies-items-container');
  
  if (stashContainer) {
    let totalDry = 0;
    stashContainer.innerHTML = labState.stash.map(s => {
      totalDry += s.dryG;
      return `
        <div style="display: flex; justify-content: space-between; align-items: center; padding: 10px 12px; background: rgba(0,0,0,0.2); border-radius: 8px; border: 1px solid var(--border-light); margin-bottom: 8px;">
          <div>
            <div style="font-size: 13px; font-weight: 700;">${s.strain} (${s.flush})</div>
            <div style="font-size: 11px; color: var(--text-secondary);">Nat: ${s.wetG}g • Waardering: ${'⭐'.repeat(parseInt(s.rating))}</div>
          </div>
          <div style="font-size: 16px; font-weight: 800; font-family: var(--font-mono); color: var(--accent-green);">${s.dryG}g</div>
        </div>
      `;
    }).join('');
    
    const totalDryEl = document.getElementById('kpi-stash-total');
    if (totalDryEl) totalDryEl.textContent = `${totalDry.toFixed(1)}g`;
  }

  if (suppliesContainer) {
    suppliesContainer.innerHTML = labState.supplies.map(sup => `
      <div style="display: flex; justify-content: space-between; align-items: center; padding: 10px 12px; background: rgba(0,0,0,0.2); border-radius: 8px; border: 1px solid var(--border-light); margin-bottom: 8px;">
        <div>
          <div style="font-size: 12px; font-weight: 600;">${sup.name}</div>
          <div style="font-size: 10px; color: ${sup.stock <= sup.low ? 'var(--accent-amber)' : 'var(--text-muted)'};">
            ${sup.stock <= sup.low ? '⚠️ Lage voorraad' : '✓ Voldoende op voorraad'}
          </div>
        </div>
        <div style="display: flex; align-items: center; gap: 8px;">
          <span style="font-family: var(--font-mono); font-size: 13px; font-weight: 700;">${sup.stock} ${sup.unit}</span>
          <button class="tool-icon-btn" onclick="adjustSupply('${sup.name}', 1)" title="Voorraad verhogen">+</button>
        </div>
      </div>
    `).join('');
  }
}

// Adjust Supply stock
function adjustSupply(name, delta) {
  const item = labState.supplies.find(s => s.name === name);
  if (item) {
    item.stock = Math.max(0, item.stock + delta);
    saveLabState();
    renderStash();
  }
}

// Substrate CVG Calculator
function calculateCVG() {
  const tubSize = parseFloat(document.getElementById('cvg-tub-size').value) || 24;
  // Standard ratios per 10L tub volume:
  // ~130g coir, ~650ml vermiculite, ~25g gypsum, ~650ml water
  const factor = tubSize / 24;
  const coir = Math.round(325 * factor);
  const verm = (1.6 * factor).toFixed(1);
  const gypsum = Math.round(50 * factor);
  const water = (1.8 * factor).toFixed(1);

  document.getElementById('cvg-coir').textContent = `${coir}g`;
  document.getElementById('cvg-verm').textContent = `${verm} L`;
  document.getElementById('cvg-gypsum').textContent = `${gypsum}g`;
  document.getElementById('cvg-water').textContent = `${water} L (Kokend)`;
}

// Interactive VPD psychrometric simulator
function updateVPDTool() {
  const t = parseFloat(document.getElementById('vpd-tool-temp').value);
  const rh = parseFloat(document.getElementById('vpd-tool-rh').value);
  document.getElementById('vpd-tool-temp-val').textContent = `${t.toFixed(1)}°C`;
  document.getElementById('vpd-tool-rh-val').textContent = `${rh.toFixed(0)}%`;
  
  const vpd = calculateVPD(t, rh);
  document.getElementById('vpd-tool-result').textContent = `${vpd} kPa`;
  
  const statusEl = document.getElementById('vpd-tool-status');
  if (vpd < 0.4) {
    statusEl.textContent = 'Condensatiegevaar / Te laag voor transpiratie';
    statusEl.style.color = 'var(--accent-red)';
  } else if (vpd <= 1.2) {
    statusEl.textContent = 'Optimaal Microklimaat voor Kolonisatie & Vruchting';
    statusEl.style.color = 'var(--accent-green)';
  } else {
    statusEl.textContent = 'Uitdrogingsgevaar / Hoge verdamping';
    statusEl.style.color = 'var(--accent-amber)';
  }
}

// Modal controls
function openModal(id) {
  const el = document.getElementById(id);
  if (el) el.classList.add('active');
}

function closeModal(id) {
  const el = document.getElementById(id);
  if (el) el.classList.remove('active');
}

// New Batch Form submission
function handleCreateBatch(e) {
  e.preventDefault();
  const strain = document.getElementById('batch-input-strain').value;
  const species = document.getElementById('batch-input-species').value;
  const phase = document.getElementById('batch-input-phase').value;
  const substrate = document.getElementById('batch-input-substrate').value;

  if (!strain) return;
  labState.projects.unshift({
    id: 'batch-' + Date.now(),
    strain,
    species: species || 'Psilocybe cubensis',
    phase: phase || 'Grain Spawn',
    progress: 10,
    daysActive: 1,
    substrate: substrate || 'Sterilized Grain',
    tempTarget: '23.5°C',
    humidityTarget: '90%'
  });

  saveLabState();
  closeModal('new-batch-modal');
  renderBatches();
}

// Keyboard shortcuts (Mac ⌘1, ⌘2, ⌘3, ⌘4, ⌘N, ⌘K)
window.addEventListener('keydown', (e) => {
  const isMeta = e.metaKey || e.ctrlKey;
  if (isMeta) {
    if (e.key === '1') { e.preventDefault(); switchTab('dashboard'); }
    else if (e.key === '2') { e.preventDefault(); switchTab('genetics'); }
    else if (e.key === '3') { e.preventDefault(); switchTab('stash'); }
    else if (e.key === '4') { e.preventDefault(); switchTab('tools'); }
    else if (e.key === 'n' || e.key === 'N') { e.preventDefault(); openModal('new-batch-modal'); }
    else if (e.key === 'k' || e.key === 'K') { e.preventDefault(); openModal('ai-vision-modal'); }
  } else if (e.key === 'Escape') {
    document.querySelectorAll('.modal-overlay').forEach(m => m.classList.remove('active'));
  }
});

// Update everything
function updateUI() {
  const vpd = calculateVPD(labState.telemetry.tempC, labState.telemetry.humidityPct);
  const vpdDisplay = document.getElementById('display-vpd');
  if (vpdDisplay) vpdDisplay.textContent = `${vpd} kPa`;
  
  renderBatches();
  renderGenetics();
  renderStash();
}

document.addEventListener('DOMContentLoaded', () => {
  updateUI();
  calculateCVG();
  updateVPDTool();
});
