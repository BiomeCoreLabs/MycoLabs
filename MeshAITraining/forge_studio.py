#!/usr/bin/env python3
"""
MycoAI Forge Studio — Visuele Web Werkbank v2 (Zero-Dependency)
================================================================
Start een lokale dark-mode web app op http://127.0.0.1:8765 waarmee je
zonder Terminal-commando's:
- Taken in je eigen backlog kunt toevoegen, aanpassen, afvinken of verwijderen
- Taal, stijl, batchgrootte en system-prompt naar jouw wens kunt instellen
- Taken uitdeelt aan gratis AI's (Gemini, ChatGPT, Claude, Grok) of Ollama
- Datasetregels en code-bouwstenen kunt doorzoeken, opschonen en trainen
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
    .wrap { max-width: 1320px; margin: 0 auto; padding: 20px; }
    .topbar {
      display: flex; flex-wrap: wrap; gap: 14px; align-items: center; justify-content: space-between;
      background: var(--card); border: 1px solid var(--border); border-radius: 16px; padding: 16px 20px;
      margin-bottom: 16px;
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

    .stats-grid { display: grid; grid-template-columns: repeat(5, 1fr); gap: 10px; margin-bottom: 16px; }
    @media (max-width: 720px) { .stats-grid { grid-template-columns: repeat(2, 1fr); } }
    .stat { background: var(--card); border: 1px solid var(--border); border-radius: 14px; padding: 12px 14px; }
    .stat .val { font-size: 22px; font-weight: 800; color: #fff; }
    .stat .lbl { font-size: 11px; color: var(--muted); margin-top: 2px; }

    .grid { display: grid; grid-template-columns: 390px 1fr; gap: 18px; align-items: start; }
    @media (max-width: 980px) { .grid { grid-template-columns: 1fr; } }
    .card { background: var(--card); border: 1px solid var(--border); border-radius: 16px; padding: 18px; }
    .card h2 { margin: 0 0 12px; font-size: 15px; color: #fff; display: flex; justify-content: space-between; align-items: center; gap: 8px; }

    .prog-wrap { background: #070d14; border-radius: 999px; height: 9px; overflow: hidden; margin-bottom: 10px; border: 1px solid var(--border); }
    .prog-bar { height: 100%; background: linear-gradient(90deg, var(--emerald), var(--cyan)); width: 0%; transition: width .3s ease; }

    .task-controls { display: flex; gap: 8px; margin-bottom: 10px; align-items: center; }
    .task-list { display: flex; flex-direction: column; gap: 8px; max-height: 540px; overflow-y: auto; padding-right: 4px; }
    .task-card {
      background: var(--card-2); border: 1px solid var(--border); border-radius: 12px; padding: 10px 12px;
      transition: all .15s; cursor: pointer;
    }
    .task-card:hover { border-color: rgba(34,211,238,0.45); }
    .task-card.active { border-color: var(--cyan); background: rgba(34,211,238,0.12); }
    .task-top { display: flex; justify-content: space-between; align-items: center; font-size: 11px; color: var(--muted); margin-bottom: 4px; gap: 6px; }
    .task-title { font-size: 13px; font-weight: 600; line-height: 1.35; color: var(--text); }
    .task-actions { display: flex; gap: 4px; align-items: center; }
    .icon-btn {
      background: rgba(255,255,255,0.06); border: 1px solid var(--border); color: var(--muted);
      border-radius: 7px; padding: 2px 7px; font-size: 11px; cursor: pointer; font-weight: 600;
    }
    .icon-btn:hover { color: #fff; border-color: var(--cyan); }
    .icon-btn.del:hover { color: #fecdd3; border-color: var(--red); background: rgba(244,63,94,0.18); }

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
      border-radius: 10px; padding: 10px 12px; font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 12px;
      line-height: 1.5; outline: none;
    }
    input[type="text"], select { font-family: inherit; }
    textarea:focus, input:focus, select:focus { border-color: var(--cyan); }

    .btn-row { display: flex; flex-wrap: wrap; gap: 8px; margin-top: 10px; align-items: center; }
    .btn {
      border: none; border-radius: 10px; padding: 9px 14px; font-size: 13px; font-weight: 700;
      cursor: pointer; display: inline-flex; align-items: center; gap: 6px; text-decoration: none;
    }
    .btn-sm { padding: 6px 10px; font-size: 12px; border-radius: 8px; }
    .btn-primary { background: linear-gradient(135deg, var(--emerald), #059669); color: #04130d; }
    .btn-cyan { background: linear-gradient(135deg, var(--cyan), #0284c7); color: #05131c; }
    .btn-amber { background: linear-gradient(135deg, var(--amber), #d97706); color: #190e02; }
    .btn-danger { background: rgba(244,63,94,0.18); color: #fecdd3; border: 1px solid rgba(244,63,94,0.4); }
    .btn-ghost { background: var(--card-2); color: var(--text); border: 1px solid var(--border); }
    .btn:disabled { opacity: 0.5; cursor: not-allowed; }

    .status-box {
      margin-top: 10px; padding: 11px 13px; border-radius: 10px; font-size: 13px; display: none;
      border: 1px solid var(--border); background: var(--card-2);
    }
    .status-box.show { display: block; }
    .status-box.ok { border-color: rgba(16,185,129,0.5); background: rgba(16,185,129,0.12); color: #a7f3d0; }
    .status-box.err { border-color: rgba(244,63,94,0.5); background: rgba(244,63,94,0.12); color: #fecdd3; }

    .stack { display: flex; flex-direction: column; gap: 16px; }
    .sample-item { background: var(--card-2); border: 1px solid var(--border); border-radius: 10px; padding: 10px 12px; font-size: 12px; }
    .sample-head { display: flex; justify-content: space-between; align-items: center; margin-bottom: 6px; gap: 8px; }
    .custom-box { margin-top: 14px; padding-top: 14px; border-top: 1px solid var(--border); }
    pre.log { background: #070d14; border: 1px solid var(--border); border-radius: 10px; padding: 10px; font-size: 11px; color: #cbd5e1; max-height: 240px; overflow: auto; white-space: pre-wrap; margin: 8px 0 0; }

    .cfg-grid { display: grid; grid-template-columns: repeat(3, 1fr); gap: 10px; margin-bottom: 10px; }
    @media (max-width: 720px) { .cfg-grid { grid-template-columns: 1fr; } }
    .field-lbl { font-size: 11px; color: var(--muted); display: block; margin-bottom: 4px; font-weight: 600; }

    .tab-row { display: flex; flex-wrap: wrap; gap: 6px; margin-bottom: 10px; align-items: center; }
    .tab-btn {
      padding: 6px 11px; border-radius: 8px; border: 1px solid var(--border); background: var(--card-2);
      color: var(--muted); font-size: 12px; font-weight: 700; cursor: pointer;
    }
    .tab-btn.active { background: rgba(34,211,238,0.16); border-color: var(--cyan); color: #fff; }

    /* Modal */
    .modal-backdrop {
      position: fixed; inset: 0; background: rgba(3, 7, 12, 0.78); backdrop-filter: blur(5px);
      display: none; align-items: center; justify-content: center; padding: 20px; z-index: 99;
    }
    .modal-backdrop.open { display: flex; }
    .modal {
      width: 100%; max-width: 560px; background: var(--card); border: 1px solid rgba(34,211,238,0.35);
      border-radius: 16px; padding: 20px; box-shadow: 0 24px 60px rgba(0,0,0,0.6);
    }
    .modal h3 { margin: 0 0 14px; font-size: 16px; }
    .modal-grid { display: grid; grid-template-columns: 1fr 1fr; gap: 10px; margin-bottom: 10px; }
  </style>
</head>
<body>
  <div class="wrap">
    <div class="topbar">
      <div class="brand">
        <h1>🍄 MycoAI Forge Studio <span style="font-size:11px;font-weight:700;color:var(--emerald);background:rgba(16,185,129,0.15);padding:3px 9px;border-radius:999px;">v2 • Volledig Aanpasbaar</span></h1>
        <p>Beheer je eigen takenlijst, pas taal & stijl aan, en bouw met gratis AI's of Ollama je eigen MycoLab AI.</p>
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
      <!-- LINKERKOLOM: BEWERKBARE TAKENLIJST -->
      <div class="card">
        <h2>
          <span>Jouw Takenlijst</span>
          <span style="display:flex;gap:6px;align-items:center;">
            <span id="lbl-progress" style="font-size:12px;color:var(--cyan);">0/0</span>
            <button class="btn btn-primary btn-sm" onclick="openTaskModal(null)">+ Nieuwe Taak</button>
          </span>
        </h2>
        <div class="prog-wrap"><div id="prog-bar" class="prog-bar"></div></div>
        <div class="task-controls">
          <input id="task-search" type="text" placeholder="Filter taken (bijv. Oesterzwam, spraak, code)..." oninput="renderTasks()" />
          <button class="btn btn-ghost btn-sm" onclick="resetTasksToDefault()" title="Herstel standaard voorbeeldenlijst">↺</button>
        </div>
        <div id="task-list" class="task-list"></div>

        <div class="custom-box">
          <h2 style="font-size:13px;margin-bottom:8px;">⚡ Snelle Losse Opdracht (Zonder Opslaan)</h2>
          <input id="custom-topic" type="text" placeholder="Bijv. King Oyster substraat met koffiedik..." style="margin-bottom:8px;" />
          <div style="display:flex;gap:8px;">
            <select id="custom-kind">
              <option value="jsonl">Training (JSONL)</option>
              <option value="eval">Toetsvragen (Eval)</option>
              <option value="code:python">Code (Python)</option>
              <option value="code:swift">Code (Swift)</option>
            </select>
            <button class="btn btn-cyan btn-sm" onclick="activateCustomTask()" style="white-space:nowrap;">Maak Prompt</button>
          </div>
        </div>
      </div>

      <!-- RECHTERKOLOM: INSTELLINGEN + STAP 1 + STAP 2 + STAP 3 + VERKENNER -->
      <div class="stack">
        <!-- INSTELLINGEN & RICHTLIJNEN -->
        <div class="card">
          <h2>
            <span>⚙️ Jouw AI-Richtlijnen & Taalvoorkeur</span>
            <button class="btn btn-ghost btn-sm" onclick="toggleSettingsPanel()" id="btn-toggle-cfg">Toon / Wijzig</button>
          </h2>
          <div id="settings-summary" style="font-size:12px;color:var(--muted);">Laden...</div>
          <div id="settings-panel" style="display:none;margin-top:12px;">
            <div class="cfg-grid">
              <div>
                <label class="field-lbl">Taal van je AI</label>
                <select id="cfg-lang">
                  <option value="nl">Nederlands</option>
                  <option value="en">Engels</option>
                  <option value="both">NL + EN gemixt</option>
                </select>
              </div>
              <div>
                <label class="field-lbl">Antwoordstijl</label>
                <select id="cfg-style">
                  <option value="concise">Kort & Krachtig (Spraak / iPhone)</option>
                  <option value="detailed">Uitgebreide Uitleg</option>
                </select>
              </div>
              <div>
                <label class="field-lbl">Regels per prompt</label>
                <select id="cfg-batch">
                  <option value="0">Standaard per AI</option>
                  <option value="5">5 regels</option>
                  <option value="10">10 regels</option>
                  <option value="15">15 regels</option>
                  <option value="20">20 regels</option>
                  <option value="30">30 regels</option>
                </select>
              </div>
            </div>
            <div style="margin-bottom:10px;">
              <label class="field-lbl">Basis-instructie (System Prompt) voor jouw model</label>
              <input id="cfg-system" type="text" />
            </div>
            <div style="display:flex;flex-wrap:wrap;gap:12px;align-items:center;justify-content:space-between;">
              <label style="font-size:12px;color:var(--muted);display:flex;align-items:center;gap:6px;cursor:pointer;">
                <input id="cfg-143" type="checkbox" checked /> Strikt App Store Guideline 1.4.3 filter (culinair & medicinaal)
              </label>
              <button class="btn btn-primary btn-sm" onclick="saveConfig()">💾 Opslaan & Prompt Vernieuwen</button>
            </div>
            <div id="cfg-status" class="status-box"></div>
          </div>
        </div>

        <!-- STAP 1 -->
        <div class="card">
          <h2><span>Stap 1 — Kies AI-Helper & Prompt (vrij aanpasbaar)</span><span id="active-task-badge" style="font-size:12px;color:var(--cyan);"></span></h2>
          <div id="ai-row" class="ai-row"></div>
          <textarea id="prompt-box" rows="9"></textarea>
          <div class="btn-row">
            <button class="btn btn-primary" onclick="copyPrompt()">📋 1. Kopieer Prompt</button>
            <a id="open-ai-link" class="btn btn-ghost" href="https://gemini.google.com/" target="_blank" rel="noopener">🌐 Open Gekozen AI ↗</a>
            <button id="btn-ollama" class="btn btn-amber" onclick="runOllama()">⚡ Voer nu uit met Lokale Ollama</button>
            <button class="btn btn-ghost btn-sm" onclick="refreshPrompt()">↺ Reset Prompttekst</button>
          </div>
          <div id="prompt-status" class="status-box"></div>
        </div>

        <!-- STAP 2 -->
        <div class="card">
          <h2><span>Stap 2 — Plak Antwoord & Voeg Toe aan Eigen AI</span><span style="font-size:11px;color:var(--muted);">JSON check + deduplicatie automatisch actief</span></h2>
          <textarea id="response-box" rows="6" placeholder="Plak hier het complete antwoord van Gemini / ChatGPT / Claude / Grok (ook markdown codeblocks worden automatisch netjes uitgepakt)..."></textarea>
          <div class="btn-row">
            <button class="btn btn-cyan" onclick="ingestResponse()">✅ 2. Valideer & Voeg Toe</button>
            <button class="btn btn-ghost" onclick="pasteFromClipboard()">📥 Plak vanaf Klembord</button>
            <button class="btn btn-ghost" onclick="document.getElementById('response-box').value=''">Wis veld</button>
          </div>
          <div id="ingest-status" class="status-box"></div>
        </div>

        <!-- STAP 3 -->
        <div class="card">
          <h2><span>Stap 3 — Train & Exporteer Sovereign MycoLab Model</span></h2>
          <div style="display:flex;flex-wrap:wrap;gap:10px;align-items:center;">
            <input id="pi-host-input" type="text" value="192.168.50.115" style="width:170px;" title="Raspberry Pi IP" />
            <label style="font-size:12px;color:var(--muted);display:flex;align-items:center;gap:6px;cursor:pointer;">
              <input id="chk-ollama-teacher" type="checkbox" /> Gebruik lokale Ollama teacher
            </label>
            <button id="btn-train" class="btn btn-primary" onclick="trainModel()">🚀 Haal Live Pi Data op & Train Model</button>
          </div>
          <div id="train-status" class="status-box"></div>
          <pre id="train-log" class="log" style="display:none;"></pre>
        </div>

        <!-- DATASET & BOUWSTENEN VERKENNER -->
        <div class="card">
          <h2><span>Dataset & Code-Bouwstenen Verkenner</span><button class="btn btn-ghost btn-sm" onclick="loadDatasetBucket()">↻ Ververs</button></h2>
          <div class="tab-row">
            <button class="tab-btn active" data-bucket="train" onclick="switchBucket('train')">Train (<span id="tb-train">0</span>)</button>
            <button class="tab-btn" data-bucket="forge" onclick="switchBucket('forge')">Eigen Forge (<span id="tb-forge">0</span>)</button>
            <button class="tab-btn" data-bucket="eval" onclick="switchBucket('eval')">Toetsvragen (<span id="tb-eval">0</span>)</button>
            <button class="tab-btn" data-bucket="extensions" onclick="switchBucket('extensions')">Code (<span id="tb-ext">0</span>)</button>
            <input id="dataset-search" type="text" placeholder="Zoek in regels..." oninput="loadDatasetBucket()" style="max-width:220px;margin-left:auto;padding:6px 10px;" />
          </div>
          <div id="samples-box" class="stack" style="gap:8px;max-height:380px;overflow-y:auto;"></div>
        </div>
      </div>
    </div>
  </div>

  <!-- TAAK TOEVOEGEN / BEWERKEN MODAL -->
  <div id="task-modal" class="modal-backdrop">
    <div class="modal">
      <h3 id="modal-title">Nieuwe Taak</h3>
      <input type="hidden" id="m-orig-id" />
      <div class="modal-grid">
        <div>
          <label class="field-lbl">Taak-ID (leeg = automatisch)</label>
          <input id="m-id" type="text" placeholder="Bijv. T09 of M01" />
        </div>
        <div>
          <label class="field-lbl">Aanbevolen AI</label>
          <select id="m-ai">
            <option value="gemini">Google Gemini (Gratis)</option>
            <option value="chatgpt">ChatGPT (Gratis)</option>
            <option value="claude">Claude (Gratis)</option>
            <option value="grok">Grok (Gratis)</option>
            <option value="ollama">Lokale Ollama (qwen3.5:4b)</option>
          </select>
        </div>
      </div>
      <div class="modal-grid">
        <div>
          <label class="field-lbl">Type taak</label>
          <select id="m-kind" onchange="toggleModalLang()">
            <option value="jsonl">Training voorbeelden (JSONL)</option>
            <option value="eval">Toetsvragen (Eval)</option>
            <option value="code">Code-bouwsteen</option>
          </select>
        </div>
        <div id="m-lang-wrap" style="display:none;">
          <label class="field-lbl">Code-taal</label>
          <select id="m-lang">
            <option value="python">Python (Pi / Scripts)</option>
            <option value="swift">Swift (iOS App)</option>
          </select>
        </div>
      </div>
      <div style="margin-bottom:10px;">
        <label class="field-lbl">Titel (korte naam van taak / paddenstoel)</label>
        <input id="m-title" type="text" placeholder="Bijv. King Oyster (Pleurotus eryngii) & Blauwe Oesterzwam" />
      </div>
      <div style="margin-bottom:12px;">
        <label class="field-lbl">Instructie / Focus (wat moet de AI precies weten of opleveren?)</label>
        <textarea id="m-focus" rows="4" style="font-family:inherit;" placeholder="Beschrijf hier temperatuur, RV, substraat, problemen of precies wat jij wilt..."></textarea>
      </div>
      <div id="modal-err" class="status-box err" style="margin-bottom:10px;"></div>
      <div style="display:flex;justify-content:space-between;gap:10px;">
        <button id="m-del-btn" class="btn btn-danger btn-sm" onclick="deleteTaskFromModal()" style="display:none;">🗑️ Verwijderen</button>
        <div style="display:flex;gap:8px;margin-left:auto;">
          <button class="btn btn-ghost" onclick="closeTaskModal()">Annuleren</button>
          <button class="btn btn-primary" onclick="saveTaskFromModal()">💾 Taak Opslaan</button>
        </div>
      </div>
    </div>
  </div>

<script>
let state = { overview: null, taskId: null, aiKey: 'gemini', isCustom: false, bucket: 'train' };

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

function escapeHtml(str) {
  return String(str || '').replace(/[&<>"']/g, m => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[m]));
}

async function loadOverview() {
  const data = await api('/api/overview');
  state.overview = data;

  const c = data.counts || {};
  document.getElementById('cnt-train').textContent = c.train ?? 0;
  document.getElementById('cnt-valid').textContent = c.valid ?? 0;
  document.getElementById('cnt-eval').textContent = c.eval ?? 0;
  document.getElementById('cnt-ext').textContent = c.extensions ?? 0;
  document.getElementById('tb-train').textContent = c.train ?? 0;
  document.getElementById('tb-forge').textContent = c.corpus ?? 0;
  document.getElementById('tb-eval').textContent = c.eval ?? 0;
  document.getElementById('tb-ext').textContent = c.extensions ?? 0;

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

  const cfg = data.config || {};
  document.getElementById('cfg-lang').value = cfg.language_mode || 'nl';
  document.getElementById('cfg-style').value = cfg.answer_style || 'concise';
  document.getElementById('cfg-batch').value = String(cfg.batch_override || 0);
  document.getElementById('cfg-system').value = cfg.system_prompt || '';
  document.getElementById('cfg-143').checked = cfg.compliance_143 !== false;
  document.getElementById('pi-host-input').value = cfg.pi_host || '192.168.50.115';
  const langMap = { nl: 'Nederlands', en: 'Engels', both: 'NL + EN' };
  const styleMap = { concise: 'Kort & Krachtig', detailed: 'Uitgebreid' };
  const batchTxt = (cfg.batch_override || 0) > 0 ? `${cfg.batch_override} regels/prompt` : 'Standaard per AI';
  document.getElementById('settings-summary').textContent =
    `Taal: ${langMap[cfg.language_mode] || 'NL'} • Stijl: ${styleMap[cfg.answer_style] || 'Kort'} • Aantal: ${batchTxt} • 1.4.3 Compliance: ${cfg.compliance_143 !== false ? 'Aan' : 'Uit'}`;

  const done = data.completed_count || 0;
  const tot = data.total_tasks || 1;
  document.getElementById('lbl-progress').textContent = `${done}/${tot} klaar`;
  document.getElementById('prog-bar').style.width = `${Math.round((done / tot) * 100)}%`;

  if (!state.isCustom && (!state.taskId || !data.tasks.some(t => t.id === state.taskId))) {
    state.taskId = data.next_task_id || data.tasks[0]?.id || null;
    const first = data.tasks.find(t => t.id === state.taskId);
    if (first?.recommended_ai) state.aiKey = first.recommended_ai;
  }

  renderTasks();
  renderAIButtons();
  await refreshPrompt();
  await loadDatasetBucket();
}

function renderTasks() {
  const list = document.getElementById('task-list');
  const q = (document.getElementById('task-search').value || '').trim().toLowerCase();
  list.innerHTML = '';

  const tasks = (state.overview?.tasks || []).filter(t => {
    if (!q) return true;
    return (t.id + ' ' + t.title + ' ' + t.focus + ' ' + t.kind).toLowerCase().includes(q);
  });

  if (!tasks.length) {
    list.innerHTML = '<div style="font-size:12px;color:var(--muted);padding:12px;">Geen taken gevonden. Klik op "+ Nieuwe Taak" om er één toe te voegen!</div>';
    return;
  }

  for (const t of tasks) {
    const card = document.createElement('div');
    card.className = 'task-card' + (!state.isCustom && state.taskId === t.id ? ' active' : '');
    const kindCls = t.kind === 'eval' ? 'eval' : (t.kind === 'code' ? 'code' : '');
    const contribs = (t.contributors || []).length ? ` • via ${t.contributors.join(', ')}` : '';
    card.innerHTML = `
      <div class="task-top">
        <span><strong>${escapeHtml(t.id)}</strong> • ${escapeHtml(t.recommended_ai)}${escapeHtml(contribs)}</span>
        <div class="task-actions">
          <span class="pill ${t.completed ? 'done' : kindCls}">${t.completed ? '✓ Klaar' : escapeHtml(t.kind)}</span>
          <button class="icon-btn" title="Markeer klaar/open" onclick="event.stopPropagation(); toggleTaskDone('${escapeHtml(t.id)}')">${t.completed ? '↺' : '✓'}</button>
          <button class="icon-btn" title="Bewerk taak" onclick="event.stopPropagation(); openTaskModal('${escapeHtml(t.id)}')">✏️</button>
          <button class="icon-btn del" title="Verwijder taak" onclick="event.stopPropagation(); quickDeleteTask('${escapeHtml(t.id)}')">🗑️</button>
        </div>
      </div>
      <div class="task-title">${escapeHtml(t.title)}</div>
    `;
    card.onclick = async () => {
      state.isCustom = false;
      state.taskId = t.id;
      state.aiKey = t.recommended_ai || 'gemini';
      renderTasks();
      renderAIButtons();
      await refreshPrompt();
    };
    list.appendChild(card);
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
    document.getElementById('active-task-badge').textContent = `Losse Opdracht (${kind})`;
    res = await api('/api/prompt', 'POST', { custom_topic: topic, kind, language, ai_key: state.aiKey });
  } else if (state.taskId) {
    document.getElementById('active-task-badge').textContent = `Taak ${state.taskId}`;
    res = await api('/api/prompt', 'POST', { task_id: state.taskId, ai_key: state.aiKey });
  } else {
    document.getElementById('active-task-badge').textContent = 'Geen taak geselecteerd';
    document.getElementById('prompt-box').value = '';
    return;
  }
  document.getElementById('prompt-box').value = res.prompt || '';
}

async function activateCustomTask() {
  const topic = document.getElementById('custom-topic').value.trim();
  if (!topic) {
    showStatus('prompt-status', false, 'Typ eerst een onderwerp bij Snelle Losse Opdracht.');
    return;
  }
  state.isCustom = true;
  renderTasks();
  await refreshPrompt();
  showStatus('prompt-status', true, 'Prompt klaar! Kopieer hem of voer uit met Ollama.');
}

// --- SETTINGS ---
function toggleSettingsPanel() {
  const p = document.getElementById('settings-panel');
  p.style.display = p.style.display === 'none' ? 'block' : 'none';
}

async function saveConfig() {
  const payload = {
    language_mode: document.getElementById('cfg-lang').value,
    answer_style: document.getElementById('cfg-style').value,
    batch_override: parseInt(document.getElementById('cfg-batch').value || '0', 10),
    system_prompt: document.getElementById('cfg-system').value,
    compliance_143: document.getElementById('cfg-143').checked,
    pi_host: document.getElementById('pi-host-input').value.trim() || '192.168.50.115',
  };
  const res = await api('/api/config', 'POST', payload);
  if (res.success) {
    showStatus('cfg-status', true, '✅ Instellingen opgeslagen en prompt vernieuwd!');
    await loadOverview();
  } else {
    showStatus('cfg-status', false, `❌ ${res.error || 'Kon niet opslaan'}`);
  }
}

// --- TASK MODAL & CRUD ---
function toggleModalLang() {
  const k = document.getElementById('m-kind').value;
  document.getElementById('m-lang-wrap').style.display = k === 'code' ? 'block' : 'none';
}

function openTaskModal(taskId) {
  document.getElementById('modal-err').className = 'status-box err';
  if (taskId) {
    const t = (state.overview?.tasks || []).find(x => x.id === taskId);
    if (!t) return;
    document.getElementById('modal-title').textContent = `Taak Bewerken (${t.id})`;
    document.getElementById('m-orig-id').value = t.id;
    document.getElementById('m-id').value = t.id;
    document.getElementById('m-title').value = t.title || '';
    document.getElementById('m-focus').value = t.focus || '';
    document.getElementById('m-kind').value = t.kind || 'jsonl';
    document.getElementById('m-lang').value = t.language || 'python';
    document.getElementById('m-ai').value = t.recommended_ai || 'gemini';
    document.getElementById('m-del-btn').style.display = 'inline-flex';
  } else {
    document.getElementById('modal-title').textContent = 'Nieuwe Eigen Taak Toevoegen';
    document.getElementById('m-orig-id').value = '';
    document.getElementById('m-id').value = '';
    document.getElementById('m-title').value = '';
    document.getElementById('m-focus').value = '';
    document.getElementById('m-kind').value = 'jsonl';
    document.getElementById('m-lang').value = 'python';
    document.getElementById('m-ai').value = 'gemini';
    document.getElementById('m-del-btn').style.display = 'none';
  }
  toggleModalLang();
  document.getElementById('task-modal').classList.add('open');
}

function closeTaskModal() {
  document.getElementById('task-modal').classList.remove('open');
}

async function saveTaskFromModal() {
  const payload = {
    original_id: document.getElementById('m-orig-id').value,
    id: document.getElementById('m-id').value.trim(),
    title: document.getElementById('m-title').value.trim(),
    focus: document.getElementById('m-focus').value.trim(),
    kind: document.getElementById('m-kind').value,
    language: document.getElementById('m-lang').value,
    recommended_ai: document.getElementById('m-ai').value,
  };
  const res = await api('/api/tasks/save', 'POST', payload);
  if (!res.success) {
    showStatus('modal-err', false, res.error || 'Vul titel en instructie in.');
    return;
  }
  closeTaskModal();
  state.isCustom = false;
  state.taskId = res.task.id;
  state.aiKey = res.task.recommended_ai || state.aiKey;
  await loadOverview();
}

async function deleteTaskFromModal() {
  const tid = document.getElementById('m-orig-id').value;
  if (!tid || !confirm(`Weet je zeker dat je taak ${tid} wilt verwijderen?`)) return;
  await api('/api/tasks/delete', 'POST', { task_id: tid });
  closeTaskModal();
  if (state.taskId === tid) state.taskId = null;
  await loadOverview();
}

async function quickDeleteTask(tid) {
  if (!confirm(`Taak ${tid} uit je lijst verwijderen?`)) return;
  await api('/api/tasks/delete', 'POST', { task_id: tid });
  if (state.taskId === tid) state.taskId = null;
  await loadOverview();
}

async function toggleTaskDone(tid) {
  await api('/api/tasks/toggle', 'POST', { task_id: tid });
  await loadOverview();
}

async function resetTasksToDefault() {
  if (!confirm('Wil je de standaard voorbeeldtaken terugzetten? Jouw eigen aanpassingen worden dan vervangen door de starter-lijst.')) return;
  await api('/api/tasks/reset', 'POST', {});
  state.taskId = null;
  await loadOverview();
}

// --- STAP 1, 2, 3 ---
async function copyPrompt() {
  const text = document.getElementById('prompt-box').value;
  try {
    await navigator.clipboard.writeText(text);
    showStatus('prompt-status', true, '✅ Prompt gekopieerd! Plak hem in de AI-chat en plak het antwoord bij Stap 2.');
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
    showStatus('ingest-status', false, 'Druk op Cmd+V in het tekstvak om te plakken.');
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
    const promptOverride = document.getElementById('prompt-box').value;
    const payload = state.isCustom
      ? { custom_topic: document.getElementById('custom-topic').value.trim(), custom_kind: kind, custom_language: language, prompt_override: promptOverride }
      : { task_id: state.taskId, prompt_override: promptOverride };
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

// --- DATASET & EXTENSIONS EXPLORER ---
function switchBucket(bucket) {
  state.bucket = bucket;
  document.querySelectorAll('.tab-btn').forEach(b => b.classList.toggle('active', b.dataset.bucket === bucket));
  loadDatasetBucket();
}

async function loadDatasetBucket() {
  const q = encodeURIComponent(document.getElementById('dataset-search').value || '');
  const res = await api(`/api/dataset?bucket=${encodeURIComponent(state.bucket)}&q=${q}`);
  const box = document.getElementById('samples-box');
  box.innerHTML = '';

  if (state.bucket === 'extensions') {
    const exts = res.items || [];
    if (!exts.length) {
      box.innerHTML = '<div style="font-size:12px;color:var(--muted);">Nog geen code-bouwstenen opgeslagen.</div>';
      return;
    }
    for (const ext of exts) {
      const d = document.createElement('div');
      d.className = 'sample-item';
      d.innerHTML = `
        <div class="sample-head">
          <strong>🧩 ${escapeHtml(ext.filename)} (${ext.lines} regels)</strong>
          <button class="icon-btn del" onclick="deleteDatasetItem('extensions', '${escapeHtml(ext.filename)}')">🗑️ Verwijder</button>
        </div>
        <pre class="log">${escapeHtml(ext.content || ext.preview)}</pre>
      `;
      box.appendChild(d);
    }
    return;
  }

  const rows = res.items || [];
  if (!rows.length) {
    box.innerHTML = '<div style="font-size:12px;color:var(--muted);">Geen voorbeelden in dit tabblad.</div>';
    return;
  }
  for (const s of rows) {
    const d = document.createElement('div');
    d.className = 'sample-item';
    d.innerHTML = `
      <div class="sample-head">
        <strong style="color:var(--cyan);">Vraag: ${escapeHtml(s.user)}</strong>
        <button class="icon-btn del" title="Verwijder dit voorbeeld" onclick="deleteDatasetItem('${escapeHtml(state.bucket)}', '${escapeHtml(s.hash)}')">🗑️</button>
      </div>
      <div style="color:#a7f3d0;"><strong>Antwoord:</strong> ${escapeHtml(s.assistant)}</div>
    `;
    box.appendChild(d);
  }
}

async function deleteDatasetItem(bucket, idOrHash) {
  if (!confirm('Dit item verwijderen uit de dataset?')) return;
  await api('/api/dataset/delete', 'POST', { bucket, key: idOrHash });
  await loadOverview();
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
            self._send_json(200, ov)
            return
        if parsed.path == "/api/dataset":
            qs = urllib.parse.parse_qs(parsed.query)
            bucket = (qs.get("bucket") or ["train"])[0]
            q = (qs.get("q") or [""])[0]
            with STUDIO_LOCK:
                if bucket == "extensions":
                    exts = forge.list_extensions()
                    if q.strip():
                        ql = q.strip().lower()
                        exts = [e for e in exts if ql in e["filename"].lower() or ql in e.get("content", "").lower()]
                    self._send_json(200, {"success": True, "items": exts})
                else:
                    items = forge.read_bucket_records(bucket=bucket, query=q, limit=40)
                    self._send_json(200, {"success": True, "items": items})
            return
        self._send_json(404, {"success": False, "error": "Niet gevonden"})

    def do_POST(self):
        parsed = urllib.parse.urlparse(self.path)
        try:
            body = self._read_json_body()
        except Exception as e:
            self._send_json(400, {"success": False, "error": f"Ongeldige JSON body: {e}"})
            return

        if parsed.path == "/api/config":
            with STUDIO_LOCK:
                cfg = forge.save_config(body)
            self._send_json(200, {"success": True, "config": cfg})
            return

        if parsed.path == "/api/tasks/save":
            with STUDIO_LOCK:
                try:
                    task = forge.upsert_task(body)
                    self._send_json(200, {"success": True, "task": task})
                except ValueError as ve:
                    self._send_json(400, {"success": False, "error": str(ve)})
            return

        if parsed.path == "/api/tasks/delete":
            with STUDIO_LOCK:
                ok = forge.delete_task(str(body.get("task_id") or ""))
            self._send_json(200 if ok else 404, {"success": ok})
            return

        if parsed.path == "/api/tasks/toggle":
            with STUDIO_LOCK:
                new_state = forge.toggle_task_completed(str(body.get("task_id") or ""), body.get("completed"))
            self._send_json(200, {"success": True, "completed": new_state})
            return

        if parsed.path == "/api/tasks/reset":
            with STUDIO_LOCK:
                tasks = forge.reset_tasks_to_default()
            self._send_json(200, {"success": True, "tasks": tasks})
            return

        if parsed.path == "/api/dataset/delete":
            bucket = str(body.get("bucket") or "")
            key = str(body.get("key") or "")
            with STUDIO_LOCK:
                if bucket == "extensions":
                    ok = forge.delete_extension(key)
                else:
                    ok = forge.delete_record_by_hash(bucket, key)
            self._send_json(200 if ok else 404, {"success": ok})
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
                    prompt_override=body.get("prompt_override"),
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
