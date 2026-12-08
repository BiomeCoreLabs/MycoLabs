#!/usr/bin/env python3
"""
MycoAI Forge Studio — Visuele Web Werkbank (Zero-Dependency)
=============================================================
Start een lokale dark-mode web app op http://127.0.0.1:8765 waarmee je
zonder Terminal-commando's micro-taken kunt uitdelen aan gratis AI's
(Gemini, ChatGPT, Claude, Grok) of je lokale Ollama (`qwen3.5:4b`),
resultaten kunt controleren op App Store Guideline 1.4.3, en met 1 klik
je eigen MycoMesh AI-dataset & model kunt trainen.
"""

import argparse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
import subprocess
import sys
import threading
import urllib.parse
import webbrowser
from typing import Any, Dict, List

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
if BASE_DIR not in sys.path:
    sys.path.insert(0, BASE_DIR)

import ai_task_forge as forge  # noqa: E402

STUDIO_LOCK = threading.Lock()


def _read_recent_samples(limit: int = 8) -> List[Dict[str, Any]]:
    samples: List[Dict[str, Any]] = []
    for path, bucket in [(forge.CORPUS_FILE, "forge"), (forge.TRAIN_FILE, "train"), (forge.EVAL_FILE, "eval")]:
        if not os.path.exists(path):
            continue
        try:
            with open(path, "r", encoding="utf-8") as f:
                lines = [ln.strip() for ln in f if ln.strip()]
            for ln in reversed(lines[-limit:]):
                obj = json.loads(ln)
                msgs = obj.get("messages") or []
                u = next((m.get("content", "") for m in msgs if m.get("role") == "user"), "")
                a = next((m.get("content", "") for m in msgs if m.get("role") == "assistant"), "")
                if u and a:
                    samples.append({"bucket": bucket, "user": u, "assistant": a})
        except Exception:
            pass
    return samples[:limit]


def _run_training_pipeline(pi_host: str, use_ollama_teacher: bool) -> Dict[str, Any]:
    py = sys.executable or "python3"
    logs: List[str] = []

    cmd_build = [py, os.path.join(BASE_DIR, "build_dataset.py")]
    if pi_host.strip():
        cmd_build += ["--pi-host", pi_host.strip()]
    if use_ollama_teacher:
        cmd_build += ["--use-ollama-teacher"]

    p1 = subprocess.run(cmd_build, capture_output=True, text=True, timeout=180)
    logs.append("$ " + " ".join(cmd_build))
    if p1.stdout:
        logs.append(p1.stdout.strip())
    if p1.stderr:
        logs.append(p1.stderr.strip())
    if p1.returncode != 0:
        return {"success": False, "log": "\n".join(logs), "error": "build_dataset.py gaf een foutmelding."}

    cmd_train = [py, os.path.join(BASE_DIR, "train_and_export.py"), "--export-mlx-script"]
    p2 = subprocess.run(cmd_train, capture_output=True, text=True, timeout=120)
    logs.append("$ " + " ".join(cmd_train))
    if p2.stdout:
        logs.append(p2.stdout.strip())
    if p2.stderr:
        logs.append(p2.stderr.strip())
    if p2.returncode != 0:
        return {"success": False, "log": "\n".join(logs), "error": "train_and_export.py gaf een foutmelding."}

    return {
        "success": True,
        "log": "\n".join(logs),
        "overview": forge.get_forge_overview(include_live_env=True),
    }


HTML_PAGE = r"""<!DOCTYPE html>
<html lang="nl">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>MycoAI Forge Studio</title>
  <style>
    :root {
      --bg: #081018;
      --card: #0f1924;
      --card-2: #152231;
      --border: rgba(255,255,255,0.09);
      --text: #e8f1f5;
      --muted: #8fa6b8;
      --emerald: #10b981;
      --cyan: #22d3ee;
      --amber: #f59e0b;
      --red: #f43f5e;
      --violet: #a78bfa;
    }
    * { box-sizing: border-box; }
    body {
      margin: 0;
      font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Segoe UI", sans-serif;
      background: radial-gradient(circle at top right, #112433 0%, var(--bg) 55%);
      color: var(--text);
      min-height: 100vh;
    }
    .wrap { max-width: 1280px; margin: 0 auto; padding: 20px; }
    .topbar {
      display: flex; flex-wrap: wrap; gap: 14px; align-items: center; justify-content: space-between;
      background: var(--card); border: 1px solid var(--border); border-radius: 16px; padding: 16px 20px;
      margin-bottom: 18px;
    }
    .brand h1 { margin: 0; font-size: 20px; letter-spacing: -0.2px; display: flex; align-items: center; gap: 10px; }
    .brand p { margin: 4px 0 0; font-size: 13px; color: var(--muted); }
    .badges { display: flex; flex-wrap: wrap; gap: 8px; }
    .badge {
      font-size: 12px; font-weight: 600; padding: 6px 11px; border-radius: 999px;
      background: var(--card-2); border: 1px solid var(--border); color: var(--muted);
      display: inline-flex; align-items: center; gap: 6px;
    }
    .dot { width: 8px; height: 8px; border-radius: 50%; background: var(--muted); }
    .dot.ok { background: var(--emerald); box-shadow: 0 0 8px var(--emerald); }
    .dot.warn { background: var(--amber); }
    .grid { display: grid; grid-template-columns: 360px 1fr; gap: 18px; align-items: start; }
    @media (max-width: 960px) { .grid { grid-template-columns: 1fr; } }
    .card {
      background: var(--card); border: 1px solid var(--border); border-radius: 16px; padding: 18px;
    }
    .card h2 { margin: 0 0 12px; font-size: 15px; color: #fff; display: flex; justify-content: space-between; align-items: center; }
    .prog-wrap { background: #070d14; border-radius: 999px; height: 9px; overflow: hidden; margin-bottom: 14px; border: 1px solid var(--border); }
    .prog-bar { height: 100%; background: linear-gradient(90deg, var(--emerald), var(--cyan)); width: 0%; transition: width .3s ease; }
    .task-list { display: flex; flex-direction: column; gap: 8px; max-height: 520px; overflow-y: auto; padding-right: 4px; }
    .task-item {
      text-align: left; width: 100%; background: var(--card-2); border: 1px solid var(--border);
      color: var(--text); padding: 10px 12px; border-radius: 12px; cursor: pointer; transition: all .15s;
    }
    .task-item:hover { border-color: rgba(34,211,238,0.45); transform: translateY(-1px); }
    .task-item.active { border-color: var(--cyan); background: rgba(34,211,238,0.12); }
    .task-top { display: flex; justify-content: space-between; align-items: center; font-size: 11px; color: var(--muted); margin-bottom: 4px; }
    .task-title { font-size: 13px; font-weight: 600; line-height: 1.35; }
    .pill { font-size: 10px; padding: 2px 7px; border-radius: 999px; background: rgba(255,255,255,0.08); text-transform: uppercase; font-weight: 700; }
    .pill.done { background: rgba(16,185,129,0.2); color: #6ee7b7; }
    .pill.eval { background: rgba(167,139,250,0.2); color: #c4b5fd; }
    .pill.code { background: rgba(245,158,11,0.2); color: #fcd34d; }
    .ai-row { display: flex; flex-wrap: wrap; gap: 8px; margin-bottom: 12px; }
    .ai-btn {
      padding: 8px 12px; border-radius: 10px; border: 1px solid var(--border); background: var(--card-2);
      color: var(--text); font-size: 12px; font-weight: 600; cursor: pointer;
    }
    .ai-btn.active { border-color: var(--emerald); background: rgba(16,185,129,0.16); color: #6ee7b7; }
    textarea, input[type="text"], select {
      width: 100%; background: #070d14; color: var(--text); border: 1px solid var(--border);
      border-radius: 12px; padding: 12px; font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 12px;
      line-height: 1.5; outline: none;
    }
    textarea:focus, input:focus, select:focus { border-color: var(--cyan); }
    .btn-row { display: flex; flex-wrap: wrap; gap: 10px; margin-top: 10px; }
    .btn {
      border: none; border-radius: 10px; padding: 10px 15px; font-size: 13px; font-weight: 700;
      cursor: pointer; display: inline-flex; align-items: center; gap: 7px; text-decoration: none;
    }
    .btn-primary { background: linear-gradient(135deg, var(--emerald), #059669); color: #04130d; }
    .btn-cyan { background: linear-gradient(135deg, var(--cyan), #0284c7); color: #05131c; }
    .btn-amber { background: linear-gradient(135deg, var(--amber), #d97706); color: #190e02; }
    .btn-ghost { background: var(--card-2); color: var(--text); border: 1px solid var(--border); }
    .btn:disabled { opacity: 0.5; cursor: not-allowed; }
    .status-box {
      margin-top: 10px; padding: 11px 13px; border-radius: 10px; font-size: 13px; display: none;
      border: 1px solid var(--border); background: var(--card-2);
    }
    .status-box.show { display: block; }
    .status-box.ok { border-color: rgba(16,185,129,0.5); background: rgba(16,185,129,0.12); color: #a7f3d0; }
    .status-box.err { border-color: rgba(244,63,94,0.5); background: rgba(244,63,94,0.12); color: #fecdd3; }
    .stats-grid { display: grid; grid-template-columns: repeat(5, 1fr); gap: 10px; margin-bottom: 16px; }
    @media (max-width: 720px) { .stats-grid { grid-template-columns: repeat(2, 1fr); } }
    .stat { background: var(--card); border: 1px solid var(--border); border-radius: 14px; padding: 12px 14px; }
    .stat .val { font-size: 22px; font-weight: 800; color: #fff; }
    .stat .lbl { font-size: 11px; color: var(--muted); margin-top: 2px; }
    .stack { display: flex; flex-direction: column; gap: 16px; }
    .sample-item { background: var(--card-2); border: 1px solid var(--border); border-radius: 10px; padding: 10px 12px; font-size: 12px; }
    .sample-item strong { color: var(--cyan); }
    .custom-box { margin-top: 14px; padding-top: 14px; border-top: 1px solid var(--border); }
    pre.log { background: #070d14; border: 1px solid var(--border); border-radius: 10px; padding: 10px; font-size: 11px; color: #cbd5e1; max-height: 220px; overflow: auto; white-space: pre-wrap; margin: 10px 0 0; }
  </style>
</head>
<body>
  <div class="wrap">
    <div class="topbar">
      <div class="brand">
        <h1>🍄 MycoAI Forge Studio <span style="font-size:12px;font-weight:600;color:var(--emerald);background:rgba(16,185,129,0.15);padding:3px 9px;border-radius:999px;">100% Lokaal & Compliant</span></h1>
        <p>Voer hapklare deeltaken aan gratis AI's (Gemini, ChatGPT, Claude, Grok) of je lokale Ollama en bouw je eigen MycoLab AI.</p>
      </div>
      <div class="badges">
        <span class="badge"><span id="dot-pi" class="dot"></span><span id="lbl-pi">Pi: controleren...</span></span>
        <span class="badge"><span id="dot-ollama" class="dot"></span><span id="lbl-ollama">Ollama: controleren...</span></span>
        <span class="badge"><span id="dot-model" class="dot"></span><span id="lbl-model">Model: controleren...</span></span>
      </div>
    </div>

    <div class="stats-grid">
      <div class="stat"><div class="val" id="cnt-train">0</div><div class="lbl">Train voorbeelden (train.jsonl)</div></div>
      <div class="stat"><div class="val" id="cnt-valid">0</div><div class="lbl">Validatie (valid.jsonl)</div></div>
      <div class="stat"><div class="val" id="cnt-eval">0</div><div class="lbl">Toetsvragen (eval.jsonl)</div></div>
      <div class="stat"><div class="val" id="cnt-ext">0</div><div class="lbl">Code-bouwstenen</div></div>
      <div class="stat"><div class="val" id="cnt-mae">—</div><div class="lbl">Fysica Model Fout (MAE)</div></div>
    </div>

    <div class="grid">
      <div class="card">
        <h2><span>Micro-Taken Backlog</span><span id="lbl-progress" style="font-size:12px;color:var(--cyan);">0/0</span></h2>
        <div class="prog-wrap"><div id="prog-bar" class="prog-bar"></div></div>
        <div id="task-list" class="task-list"></div>

        <div class="custom-box">
          <h2 style="font-size:13px;margin-bottom:8px;">✨ Vrij Onderwerp (Eigen Taak)</h2>
          <input id="custom-topic" type="text" placeholder="Bijv. King Oyster substraat met koffiedik of Swift VPD check" style="font-family:inherit;margin-bottom:8px;" />
          <div style="display:flex;gap:8px;">
            <select id="custom-kind" style="font-family:inherit;">
              <option value="jsonl">Training (JSONL)</option>
              <option value="eval">Toetsvragen (Eval)</option>
              <option value="code:python">Code (Python)</option>
              <option value="code:swift">Code (Swift)</option>
            </select>
            <button class="btn btn-cyan" onclick="activateCustomTask()" style="white-space:nowrap;">Maak Prompt</button>
          </div>
        </div>
      </div>

      <div class="stack">
        <div class="card">
          <h2><span>Stap 1 — Kies AI-Helper & Kopieer Kant-en-Klare Opdracht</span><span id="active-task-badge" style="font-size:12px;color:var(--muted);"></span></h2>
          <div id="ai-row" class="ai-row"></div>
          <textarea id="prompt-box" rows="10" readonly></textarea>
          <div class="btn-row">
            <button class="btn btn-primary" onclick="copyPrompt()">📋 1. Kopieer Prompt</button>
            <a id="open-ai-link" class="btn btn-ghost" href="https://gemini.google.com/" target="_blank" rel="noopener">🌐 Open Gekozen AI ↗</a>
            <button id="btn-ollama" class="btn btn-amber" onclick="runOllama()">⚡ Voer nu uit met Lokale Ollama</button>
          </div>
          <div id="prompt-status" class="status-box"></div>
        </div>

        <div class="card">
          <h2><span>Stap 2 — Plak Antwoord & Voeg Toe aan Eigen AI</span><span style="font-size:11px;color:var(--muted);">Guideline 1.4.3 filter + deduplicatie automatisch actief</span></h2>
          <textarea id="response-box" rows="7" placeholder="Plak hier het complete antwoord van Gemini / ChatGPT / Claude / Grok (ook markdown codeblocks worden automatisch netjes uitgepakt)..."></textarea>
          <div class="btn-row">
            <button class="btn btn-cyan" onclick="ingestResponse()">✅ 2. Valideer & Voeg Toe</button>
            <button class="btn btn-ghost" onclick="pasteFromClipboard()">📥 Plak vanaf Klembord</button>
            <button class="btn btn-ghost" onclick="document.getElementById('response-box').value=''">Wis veld</button>
          </div>
          <div id="ingest-status" class="status-box"></div>
        </div>

        <div class="card">
          <h2><span>Stap 3 — Train & Exporteer Sovereign MycoLab Model</span></h2>
          <div style="display:flex;flex-wrap:wrap;gap:10px;align-items:center;">
            <input id="pi-host-input" type="text" value="192.168.50.115" style="width:180px;font-family:inherit;" title="Raspberry Pi IP" />
            <label style="font-size:12px;color:var(--muted);display:flex;align-items:center;gap:6px;cursor:pointer;">
              <input id="chk-ollama-teacher" type="checkbox" /> Gebruik lokale Ollama teacher voor extra scenario's
            </label>
            <button id="btn-train" class="btn btn-primary" onclick="trainModel()">🚀 Haal Live Pi Data op & Train Model</button>
          </div>
          <div id="train-status" class="status-box"></div>
          <pre id="train-log" class="log" style="display:none;"></pre>
        </div>

        <div class="card">
          <h2><span>Recente Dataset Regels & Code-Bouwstenen</span><button class="btn btn-ghost" style="padding:4px 10px;font-size:11px;" onclick="loadOverview()">↻ Ververs</button></h2>
          <div id="samples-box" class="stack" style="gap:8px;"></div>
        </div>
      </div>
    </div>
  </div>

<script>
let state = { overview: null, taskId: 'T01', aiKey: 'gemini', isCustom: false };

async function api(url, method = 'GET', body = null) {
  const opts = { method, headers: {} };
  if (body !== null) {
    opts.headers['Content-Type'] = 'application/json';
    opts.body = JSON.stringify(body);
  }
  const res = await fetch(url, opts);
  return await res.json();
}

function showStatus(id, ok, msg) {
  const el = document.getElementById(id);
  el.className = 'status-box show ' + (ok ? 'ok' : 'err');
  el.textContent = msg;
}

async function loadOverview() {
  const data = await api('/api/overview');
  state.overview = data;

  const c = data.counts || {};
  document.getElementById('cnt-train').textContent = c.train ?? 0;
  document.getElementById('cnt-valid').textContent = c.valid ?? 0;
  document.getElementById('cnt-eval').textContent = c.eval ?? 0;
  document.getElementById('cnt-ext').textContent = c.extensions ?? 0;

  const env = data.env || {};
  const pi = env.pi || {};
  document.getElementById('dot-pi').className = 'dot ' + (pi.online ? 'ok' : 'warn');
  document.getElementById('lbl-pi').textContent = pi.online
    ? `Pi Online (${pi.online_nodes} nodes • Fase 2: ${pi.readiness_pct}%)`
    : 'Pi Offline (gebruik lokale data)';

  const ol = env.ollama || {};
  document.getElementById('dot-ollama').className = 'dot ' + (ol.online ? 'ok' : 'warn');
  document.getElementById('lbl-ollama').textContent = ol.online
    ? `Ollama Online (${(ol.models || []).slice(0,2).join(', ') || 'klaar'})`
    : 'Ollama Offline';

  const md = env.model || {};
  document.getElementById('dot-model').className = 'dot ' + (md.weights_ready ? 'ok' : 'warn');
  document.getElementById('lbl-model').textContent = md.weights_ready
    ? `Eigen Model Klaar (${md.training_samples} samples)`
    : 'Model nog niet getraind';
  document.getElementById('cnt-mae').textContent = md.mae_pct != null ? `${md.mae_pct}%` : '—';

  const done = data.completed_count || 0;
  const tot = data.total_tasks || 1;
  document.getElementById('lbl-progress').textContent = `${done}/${tot} klaar`;
  document.getElementById('prog-bar').style.width = `${Math.round((done / tot) * 100)}%`;

  if (!state.isCustom && (!state.taskId || !data.tasks.some(t => t.id === state.taskId))) {
    state.taskId = data.next_task_id || data.tasks[0]?.id || 'T01';
  }

  renderTasks();
  renderAIButtons();
  renderSamples(data.recent_samples || [], data.extensions || []);
  await refreshPrompt();
}

function renderTasks() {
  const list = document.getElementById('task-list');
  list.innerHTML = '';
  for (const t of (state.overview?.tasks || [])) {
    const btn = document.createElement('button');
    btn.className = 'task-item' + (!state.isCustom && state.taskId === t.id ? ' active' : '');
    const kindCls = t.kind === 'eval' ? 'eval' : (t.kind === 'code' ? 'code' : '');
    const contribs = (t.contributors || []).length ? ` • via ${t.contributors.join(', ')}` : '';
    btn.innerHTML = `
      <div class="task-top">
        <span><strong>${t.id}</strong> • aanbevolen: ${t.recommended_ai}${contribs}</span>
        <span class="pill ${t.completed ? 'done' : kindCls}">${t.completed ? '✓ Klaar' : t.kind}</span>
      </div>
      <div class="task-title">${t.title}</div>
    `;
    btn.onclick = async () => {
      state.isCustom = false;
      state.taskId = t.id;
      state.aiKey = t.recommended_ai || 'gemini';
      renderTasks();
      renderAIButtons();
      await refreshPrompt();
    };
    list.appendChild(btn);
  }
}

function renderAIButtons() {
  const row = document.getElementById('ai-row');
  row.innerHTML = '';
  const profiles = state.overview?.ai_profiles || {};
  for (const [k, info] of Object.entries(profiles)) {
    const btn = document.createElement('button');
    btn.className = 'ai-btn' + (state.aiKey === k ? ' active' : '');
    btn.textContent = info.label;
    btn.onclick = async () => {
      state.aiKey = k;
      renderAIButtons();
      await refreshPrompt();
    };
    row.appendChild(btn);
  }
  const activeUrl = profiles[state.aiKey]?.url || 'https://gemini.google.com/';
  const link = document.getElementById('open-ai-link');
  link.href = activeUrl;
  link.style.display = state.aiKey === 'ollama' ? 'none' : 'inline-flex';
}

function parseCustomKind() {
  const raw = document.getElementById('custom-kind').value;
  if (raw.startsWith('code:')) return { kind: 'code', language: raw.split(':')[1] };
  return { kind: raw, language: 'python' };
}

async function refreshPrompt() {
  let res;
  if (state.isCustom) {
    const topic = document.getElementById('custom-topic').value.trim();
    const { kind, language } = parseCustomKind();
    document.getElementById('active-task-badge').textContent = `Vrije Taak (${kind})`;
    res = await api('/api/prompt', 'POST', { custom_topic: topic, kind, language, ai_key: state.aiKey });
  } else {
    document.getElementById('active-task-badge').textContent = `Taak ${state.taskId}`;
    res = await api('/api/prompt', 'POST', { task_id: state.taskId, ai_key: state.aiKey });
  }
  document.getElementById('prompt-box').value = res.prompt || '';
}

async function activateCustomTask() {
  const topic = document.getElementById('custom-topic').value.trim();
  if (!topic) {
    showStatus('prompt-status', false, 'Typ eerst een onderwerp bij Vrij Onderwerp.');
    return;
  }
  state.isCustom = true;
  renderTasks();
  await refreshPrompt();
  showStatus('prompt-status', true, 'Eigen prompt klaar! Klik nu op "1. Kopieer Prompt" of "Voer uit met Ollama".');
}

async function copyPrompt() {
  const text = document.getElementById('prompt-box').value;
  try {
    await navigator.clipboard.writeText(text);
    showStatus('prompt-status', true, '✅ Prompt gekopieerd! Plak hem nu in de gekozen AI-chat en plak het antwoord hieronder in Stap 2.');
  } catch (e) {
    document.getElementById('prompt-box').select();
    document.execCommand('copy');
    showStatus('prompt-status', true, '✅ Prompt gekopieerd via fallback!');
  }
}

async function pasteFromClipboard() {
  try {
    const txt = await navigator.clipboard.readText();
    document.getElementById('response-box').value = txt;
  } catch (e) {
    showStatus('ingest-status', false, 'Browser staat direct plakken niet toe; druk gewoon op Cmd+V in het tekstvak.');
  }
}

async function ingestResponse() {
  const raw = document.getElementById('response-box').value.trim();
  if (!raw) {
    showStatus('ingest-status', false, 'Plak eerst het antwoord van de AI in het tekstvak.');
    return;
  }
  const { kind, language } = parseCustomKind();
  const payload = {
    raw_text: raw,
    task_id: state.isCustom ? 'CUSTOM' : state.taskId,
    ai_name: state.aiKey,
    custom_kind: kind,
    custom_language: language,
  };
  const res = await api('/api/ingest', 'POST', payload);
  if (!res.success) {
    const w = (res.warnings || []).join(' | ');
    showStatus('ingest-status', false, `❌ ${res.error}${w ? ' — ' + w : ''}`);
    return;
  }
  document.getElementById('response-box').value = '';
  if (res.kind === 'code') {
    showStatus('ingest-status', true, `✅ Code-bouwsteen veilig opgeslagen in ${res.saved_path}`);
  } else {
    const warnTxt = (res.warnings || []).length ? ` (${res.warnings.length} opmerkingen)` : '';
    showStatus('ingest-status', true, `✅ ${res.parsed} gevalideerd, ${res.added_unique} uniek toegevoegd! Totaal nu train=${res.train_count}, valid=${res.valid_count}.${warnTxt}`);
  }
  await loadOverview();
}

async function runOllama() {
  const btn = document.getElementById('btn-ollama');
  btn.disabled = true;
  btn.textContent = '⏳ Lokale Ollama denkt na...';
  try {
    const { kind, language } = parseCustomKind();
    const payload = state.isCustom
      ? { custom_topic: document.getElementById('custom-topic').value.trim(), custom_kind: kind, custom_language: language }
      : { task_id: state.taskId };
    const res = await api('/api/run_ollama', 'POST', payload);
    if (!res.success) {
      showStatus('prompt-status', false, `❌ ${res.error}`);
    } else {
      showStatus('prompt-status', true, `⚡ Ollama (qwen3.5:4b) klaar! ${res.added_unique} unieke voorbeelden toegevoegd.`);
      await loadOverview();
    }
  } finally {
    btn.disabled = false;
    btn.textContent = '⚡ Voer nu uit met Lokale Ollama';
  }
}

async function trainModel() {
  const btn = document.getElementById('btn-train');
  const logEl = document.getElementById('train-log');
  btn.disabled = true;
  btn.textContent = '⏳ Dataset bouwen & Model trainen...';
  try {
    const res = await api('/api/train', 'POST', {
      pi_host: document.getElementById('pi-host-input').value.trim(),
      use_ollama_teacher: document.getElementById('chk-ollama-teacher').checked,
    });
    logEl.style.display = 'block';
    logEl.textContent = res.log || '';
    if (!res.success) {
      showStatus('train-status', false, `❌ ${res.error}`);
    } else {
      showStatus('train-status', true, '🎉 Eigen dataset samengevoegd + lokaal MycoMesh model opnieuw getraind!');
      await loadOverview();
    }
  } finally {
    btn.disabled = false;
    btn.textContent = '🚀 Haal Live Pi Data op & Train Model';
  }
}

function renderSamples(samples, extensions) {
  const box = document.getElementById('samples-box');
  box.innerHTML = '';
  for (const ext of extensions.slice(0, 4)) {
    const d = document.createElement('div');
    d.className = 'sample-item';
    d.innerHTML = `<strong>🧩 Bouwsteen: ${ext.filename}</strong> (${ext.lines} regels)<pre class="log">${escapeHtml(ext.preview)}</pre>`;
    box.appendChild(d);
  }
  for (const s of samples.slice(0, 5)) {
    const d = document.createElement('div');
    d.className = 'sample-item';
    d.innerHTML = `<strong>[${s.bucket}] Vraag:</strong> ${escapeHtml(s.user)}<br/><span style="color:#a7f3d0;"><strong>Antwoord:</strong> ${escapeHtml(s.assistant)}</span>`;
    box.appendChild(d);
  }
  if (!box.children.length) {
    box.innerHTML = '<div style="font-size:12px;color:var(--muted);">Nog geen voorbeelden weergegeven.</div>';
  }
}

function escapeHtml(str) {
  return String(str || '').replace(/[&<>"']/g, m => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[m]));
}

loadOverview();
</script>
</body>
</html>
"""


class StudioHandler(BaseHTTPRequestHandler):
    def log_message(self, format: str, *args: Any) -> None:
        return

    def _send_json(self, status: int, data: Dict[str, Any]):
        body = json.dumps(data, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _send_html(self, html: str):
        body = html.encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _read_json_body(self) -> Dict[str, Any]:
        length = int(self.headers.get("Content-Length") or 0)
        if length <= 0:
            return {}
        raw = self.rfile.read(length).decode("utf-8", errors="replace")
        return json.loads(raw) if raw.strip() else {}

    def do_GET(self):
        parsed = urllib.parse.urlparse(self.path)
        if parsed.path in ("/", "/index.html"):
            self._send_html(HTML_PAGE)
            return
        if parsed.path == "/api/overview":
            with STUDIO_LOCK:
                ov = forge.get_forge_overview(include_live_env=True)
                ov["recent_samples"] = _read_recent_samples(limit=6)
            self._send_json(200, ov)
            return
        self._send_json(404, {"success": False, "error": "Niet gevonden"})

    def do_POST(self):
        parsed = urllib.parse.urlparse(self.path)
        try:
            body = self._read_json_body()
        except Exception as e:
            self._send_json(400, {"success": False, "error": f"Ongeldige JSON body: {e}"})
            return

        if parsed.path == "/api/prompt":
            ai_key = str(body.get("ai_key") or "gemini").lower()
            custom_topic = str(body.get("custom_topic") or "").strip()
            if custom_topic:
                prompt = forge.build_custom_prompt(
                    topic=custom_topic,
                    ai_key=ai_key,
                    kind=str(body.get("kind") or "jsonl"),
                    language=str(body.get("language") or "python"),
                )
                self._send_json(200, {"success": True, "prompt": prompt})
                return
            state = forge.load_state()
            task = forge.pick_next_task(state, task_id=body.get("task_id"))
            if not task:
                self._send_json(404, {"success": False, "error": "Taak niet gevonden"})
                return
            prompt = forge.build_prompt_for_task(task, ai_key)
            self._send_json(200, {"success": True, "prompt": prompt})
            return

        if parsed.path == "/api/ingest":
            with STUDIO_LOCK:
                res = forge.ingest_text(
                    raw_text=str(body.get("raw_text") or ""),
                    task_id=body.get("task_id"),
                    ai_name=body.get("ai_name"),
                    custom_kind=body.get("custom_kind"),
                    custom_language=str(body.get("custom_language") or "python"),
                )
            self._send_json(200 if res.get("success") else 400, res)
            return

        if parsed.path == "/api/run_ollama":
            with STUDIO_LOCK:
                res = forge.run_ollama_for_task(
                    model=str(body.get("model") or "qwen3.5:4b"),
                    task_id=body.get("task_id"),
                    custom_topic=body.get("custom_topic"),
                    custom_kind=str(body.get("custom_kind") or "jsonl"),
                    custom_language=str(body.get("custom_language") or "python"),
                )
            self._send_json(200 if res.get("success") else 503, res)
            return

        if parsed.path == "/api/train":
            with STUDIO_LOCK:
                res = _run_training_pipeline(
                    pi_host=str(body.get("pi_host") or forge.DEFAULT_PI_HOST),
                    use_ollama_teacher=bool(body.get("use_ollama_teacher")),
                )
            self._send_json(200 if res.get("success") else 500, res)
            return

        self._send_json(404, {"success": False, "error": "Onbekend endpoint"})


def main():
    parser = argparse.ArgumentParser(description="Start de visuele MycoAI Forge Web Studio")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--no-open", action="store_true", help="Open de browser niet automatisch")
    args = parser.parse_args()

    ThreadingHTTPServer.allow_reuse_address = True
    server = ThreadingHTTPServer((args.host, args.port), StudioHandler)
    url = f"http://{args.host}:{args.port}"
    print(f"\n🍄 MycoAI Forge Studio draait op: {url}")
    print("   Druk Ctrl+C om te stoppen.\n")

    if not args.no_open:
        threading.Timer(0.5, lambda: webbrowser.open(url)).start()

    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\n[Forge Studio] Netjes gestopt.")
        server.server_close()


if __name__ == "__main__":
    main()
