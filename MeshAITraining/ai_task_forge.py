#!/usr/bin/env python3
"""
MycoAI Task Forge — Multi-AI Micro-Task Generator & Knowledge Merger
=====================================================================
Maakt van elke gratis AI (Gemini, ChatGPT, Claude, Grok) of je eigen lokale
Ollama (`qwen3.5:4b`) een gerichte werker die één hapklare deeltaak uitvoert.
Elke output wordt gevalideerd (JSON-schema + App Store Guideline 1.4.3 check
+ deduplicatie) en samengevoegd tot één 100% eigen sovereign trainingsdataset
en optionele code-bouwstenen.

Gebruik CLI:
  python3 MeshAITraining/ai_task_forge.py status
  python3 MeshAITraining/ai_task_forge.py next --ai chatgpt --copy
  python3 MeshAITraining/ai_task_forge.py ingest --from-clipboard
  python3 MeshAITraining/ai_task_forge.py run-ollama --model qwen3.5:4b

Of start de visuele Web Studio:
  python3 MeshAITraining/forge_studio.py
"""

import argparse
import hashlib
import json
import os
import re
import subprocess
import time
import urllib.request
from typing import Any, Dict, List, Optional, Tuple

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT_DIR = os.path.dirname(BASE_DIR)
DATASET_DIR = os.path.join(BASE_DIR, "dataset")
ARTIFACTS_DIR = os.path.join(BASE_DIR, "artifacts")
FORGE_DIR = os.path.join(BASE_DIR, "forge")
EXTENSIONS_DIR = os.path.join(FORGE_DIR, "extensions")
STATE_FILE = os.path.join(FORGE_DIR, "forge_state.json")
ACTIVE_PROMPT_FILE = os.path.join(FORGE_DIR, "active_prompt.txt")
CORPUS_FILE = os.path.join(DATASET_DIR, "forge_corpus.jsonl")
EVAL_FILE = os.path.join(DATASET_DIR, "eval.jsonl")
TRAIN_FILE = os.path.join(DATASET_DIR, "train.jsonl")
VALID_FILE = os.path.join(DATASET_DIR, "valid.jsonl")
WEIGHTS_FILE = os.path.join(ARTIFACTS_DIR, "chamber_weights.json")
COREML_PKG = os.path.join(ARTIFACTS_DIR, "MycoMeshCoPilot.mlpackage")
EXP_FILE = os.path.join(ROOT_DIR, "PiServer", "mesh_experiences.json")
DEFAULT_PI_HOST = "192.168.50.115"
MYCOLAB_UA = "MycoLab/1.0 CFNetwork/1568 Darwin/24.0"

# Strikt culinaire & medicinale compliance (Guideline 1.4.3)
BLOCKED_TERMS = [
    "psilocybin", "psilocin", "psilocybe", "cubensis", "magic mushroom",
    "paddo", "hallucinog", "psychedelic", "psychedelisch", "trippen",
    "golden teacher", "penis envy", "liberty cap",
]

AI_PROFILES = {
    "gemini": {
        "label": "Google Gemini (Gratis)",
        "url": "https://gemini.google.com/",
        "style_hint": "Gebruik je grote context om veel variatie in temperatuur, RV en VPD aan te brengen binnen één JSONL-blok.",
        "batch_size": 15,
    },
    "chatgpt": {
        "label": "ChatGPT (Gratis)",
        "url": "https://chatgpt.com/",
        "style_hint": "Werk beknopt en strikt volgens het gevraagde JSONL-formaat zonder extra uitleg vooraf of achteraf.",
        "batch_size": 12,
    },
    "claude": {
        "label": "Claude (Gratis)",
        "url": "https://claude.ai/",
        "style_hint": "Lever natuurlijk, precies Nederlands/Engels laboratoriumadvies met scherpe aandacht voor veiligheidsinterlocks.",
        "batch_size": 12,
    },
    "grok": {
        "label": "Grok (Gratis)",
        "url": "https://grok.com/",
        "style_hint": "Bedenk creatieve maar fysisch realistische randgevallen uit een echte kweekkamer.",
        "batch_size": 10,
    },
    "ollama": {
        "label": "Lokale Ollama (qwen3.5:4b)",
        "url": "http://localhost:11434",
        "style_hint": "Geef exact N geldige JSONL-regels zonder extra commentaar.",
        "batch_size": 6,
    },
}

FORGE_TASKS: List[Dict[str, Any]] = [
    {
        "id": "T01",
        "kind": "jsonl",
        "title": "Oesterzwam (Pleurotus ostreatus) Klimaat & FAE Scenario's",
        "recommended_ai": "gemini",
        "focus": "Kolonisatie (22-24°C), vruchtzetting (15-19°C, 88-92% RV), hoge FAE-behoefte tegen langgerekte stelen, en mist-lockout (120s wachttijd na bevochtiging).",
    },
    {
        "id": "T02",
        "kind": "jsonl",
        "title": "Pruikzwam / Lion's Mane (Hericium erinaceus) Vocht & Stekels",
        "recommended_ai": "claude",
        "focus": "Gevoeligheid voor uitdroging versus direct natnevelen, ideale RV 90-94%, VPD 0.12-0.25 kPa, zachte luchtcirculatie en vroege pinning-signalen.",
    },
    {
        "id": "T03",
        "kind": "jsonl",
        "title": "Shiitake (Lentinula edodes) & Reishi (Ganoderma lucidum) Sturing",
        "recommended_ai": "chatgpt",
        "focus": "Temperatuurschok & lichtcyclus (12u/12u) voor Shiitake; warme fase (23-26°C) en CO2/FAE-vorming (gewei vs waaier) voor Reishi.",
    },
    {
        "id": "T04",
        "kind": "jsonl",
        "title": "Steriele Cleanroom & Besmettings-Triage (Lab Veiligheid)",
        "recommended_ai": "claude",
        "focus": "Herkennen en veilig afhandelen van Trichoderma (groen), Cobweb-schimmel, bacteriële wet-spot en steriel agar/liquid culture werk.",
    },
    {
        "id": "T05",
        "kind": "jsonl",
        "title": "Tentfysica Randgevallen & Interlock Bescherming",
        "recommended_ai": "grok",
        "focus": "Mist-overshoot voorkomen, waarom afzuiging 120s vergrendelt tijdens/na bevochtiging, omgaan met sensor-uitval of plotselinge temperatuurdaling.",
    },
    {
        "id": "T06",
        "kind": "jsonl",
        "title": "Hands-Free Spraak Assistent (Korte TTS Antwoorden NL + EN)",
        "recommended_ai": "chatgpt",
        "focus": "Ultrakorte antwoorden (maximaal 1-2 zinnen) voor spraakgestuurde bediening in de cleanroom: timers, statusvragen, hardware-toggles, batchnotities.",
    },
    {
        "id": "T07",
        "kind": "jsonl",
        "title": "Substraat, Graanbroed & Sterilisatie Recepturen",
        "recommended_ai": "gemini",
        "focus": "Vochtgehalte van graanbroed (rogge/gierst), hardhoutzaagsel + tarwezemelen (Master's Mix), CVG verhoudingen en sterilisatieduur bij 15 PSI / 121°C.",
    },
    {
        "id": "T08",
        "kind": "eval",
        "title": "Objectieve Evaluatie / Benchmark Testset",
        "recommended_ai": "claude",
        "focus": "Moeilijke toetsvragen om te meten of ons eigen MycoLab AI-model geen fouten maakt op fysica, VPD-berekening en interlock-regels.",
    },
    {
        "id": "L01",
        "kind": "jsonl",
        "title": "Distillatie van Echte Raspberry Pi Tent-Metingen",
        "recommended_ai": "gemini",
        "focus": "Zet recente echte schakelacties en RV-delta's uit jouw live Raspberry Pi om in scherpe kweekkamer-adviezen.",
    },
    {
        "id": "C01",
        "kind": "code",
        "language": "python",
        "title": "Code-bouwsteen: Dauwpunt & Condensatie-risico Detector (Python)",
        "recommended_ai": "claude",
        "focus": "Schrijf één zelfstandige Python-functie `detect_condensation_risk(temp_c: float, humidity_pct: float, wall_temp_delta_c: float = 1.5) -> dict` die zonder externe libraries dauwpunt (Magnus-formule) en condens-risico (low/medium/high) berekent voor de Pi.",
    },
    {
        "id": "C02",
        "kind": "code",
        "language": "swift",
        "title": "Code-bouwsteen: Groeifase Klimaat-Score Helper (Swift)",
        "recommended_ai": "chatgpt",
        "focus": "Schrijf één pure Swift functie `computeClimateComfortScore(tempC: Double, humidityPct: Double, targetTempC: Double, targetHumidityPct: Double) -> Int` (0-100) met korte NL-toelichting en XCTest/Swift Testing testje voor in MycoLab.",
    },
]


def load_state() -> Dict[str, Any]:
    if os.path.exists(STATE_FILE):
        try:
            with open(STATE_FILE, "r", encoding="utf-8") as f:
                return json.load(f)
        except Exception:
            pass
    return {"completed": [], "runs": []}


def save_state(state: Dict[str, Any]):
    os.makedirs(FORGE_DIR, exist_ok=True)
    tmp = STATE_FILE + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(state, f, indent=2, ensure_ascii=False)
    os.replace(tmp, STATE_FILE)


def load_recent_pi_telemetry_snippet(pi_host: str = DEFAULT_PI_HOST) -> str:
    try:
        req = urllib.request.Request(
            f"http://{pi_host}:8088/api/mesh/history?limit=10",
            headers={"User-Agent": MYCOLAB_UA},
        )
        with urllib.request.urlopen(req, timeout=2.5) as resp:
            data = json.loads(resp.read().decode("utf-8"))
            exps = data.get("experiences") or []
            if isinstance(exps, list) and exps:
                return json.dumps(exps[:8], indent=2, ensure_ascii=False)
    except Exception:
        pass

    if os.path.exists(EXP_FILE):
        try:
            with open(EXP_FILE, "r", encoding="utf-8") as f:
                exps = json.load(f)
            if isinstance(exps, list) and exps:
                return json.dumps(exps[-8:], indent=2, ensure_ascii=False)
        except Exception:
            pass

    return "(De live Pi verzamelt nu nieuwe tent-events; gebruik realistische waarden: RV 78-94%, Temp 16-24°C, Mist +1.6%/min, FAE -1.2%/min.)"


def pick_next_task(state: Dict[str, Any], task_id: Optional[str] = None) -> Optional[Dict[str, Any]]:
    done = set(state.get("completed") or [])
    if task_id:
        for t in FORGE_TASKS:
            if t["id"].lower() == task_id.lower():
                return t
        return None
    for t in FORGE_TASKS:
        if t["id"] not in done:
            return t
    return None


def build_prompt_for_task(task: Dict[str, Any], ai_key: str) -> str:
    profile = AI_PROFILES.get(ai_key, AI_PROFILES["chatgpt"])
    count = profile["batch_size"]

    if task.get("kind") == "code":
        lang = task.get("language", "python").upper()
        return f"""Je helpt een kleine, 100% zelfstandige bouwsteen schrijven voor MycoLab (slimme culinaire/medicinale paddenstoelenkweek-app).

TAAK [{task['id']}]: {task['title']}
DOELGROEP-AI PROFIEL: {profile['label']}
OPDRACHT: {task['focus']}

REGELS:
1. Gebruik geen externe betaalde libraries of cloud API's.
2. Focus uitsluitend op culinaire en medicinale teelt (App Store Guideline 1.4.3).
3. Geef één schoon {lang}-codeblok met duidelijke docstrings en één korte unit test. Geen overbodige tekst eromheen."""

    extra_ctx = ""
    if task["id"] == "L01":
        extra_ctx = f"\nEchte telemetry-logs van onze Raspberry Pi:\n{load_recent_pi_telemetry_snippet()}\n"

    target_note = (
        "Dit zijn EVALUATIE-vragen (moeilijk & toetsend)."
        if task["kind"] == "eval"
        else "Dit zijn TRAININGS-voorbeelden voor een klein 0.5B-0.8B edge model."
    )

    return f"""Je helpt mee bouwen aan MycoMesh AI: een 100% lokaal, open/eigen AI-model voor MycoLab (een iOS + Raspberry Pi slimme paddenstoelenkweek-app).

TAAK [{task['id']}]: {task['title']}
DOELGROEP-AI PROFIEL: {profile['label']}
AANTAL VOORBEELDEN: Exact {count} unieke regels
FOCUS: {task['focus']}
TYPE: {target_note}
{extra_ctx}
HARDE REGELS:
1. COMPLIANCE (App Store Guideline 1.4.3): Gebruik UITSLUITEND culinaire en medicinale soorten (zoals Pleurotus ostreatus, Hericium erinaceus, Lentinula edodes, Ganoderma lucidum, Agaricus bisporus). Noem NOOIT gereguleerde/psychedelische soorten of termen.
2. HARDWARE-INTERLOCKS: De Raspberry Pi vergrendelt afzuiging (FAE) altijd 120 seconden tijdens en na bevochtiging zodat nevel kan neerslaan. Respecteer dit altijd in elk advies.
3. OUTPUT FORMAAT: Antwoord ALLEEN met {count} losse JSONL-regels (1 geldig JSON-object per regel, geen nummering, geen markdown-uitleg). Elk JSON-object heeft EXACT deze structuur:
{{"messages":[{{"role":"system","content":"Je bent MycoMesh Co-Pilot voor culinaire en medicinale teelt. Respecteer Pi veiligheidsinterlocks en geef compact, praktisch labadvies."}},{{"role":"user","content":"..."}},{{"role":"assistant","content":"..."}}]}}

INSTRUCTIE VOOR JOUW ANTWOORD:
{profile['style_hint']}
Begin direct met regel 1 van de {count} JSONL-regels."""


def build_custom_prompt(topic: str, ai_key: str, kind: str = "jsonl", language: str = "python") -> str:
    clean_topic = topic.strip() or "Algemene culinaire teelt optimalisatie"
    pseudo_task = {
        "id": "CUSTOM",
        "kind": kind if kind in ("jsonl", "eval", "code") else "jsonl",
        "language": language if language in ("python", "swift") else "python",
        "title": f"Vrij Onderwerp: {clean_topic[:80]}",
        "focus": clean_topic,
    }
    return build_prompt_for_task(pseudo_task, ai_key)


def contains_blocked_terms(text: str) -> Optional[str]:
    low = text.lower()
    for term in BLOCKED_TERMS:
        if term in low:
            return term
    return None


def extract_valid_chatml_records(raw_text: str) -> Tuple[List[Dict[str, Any]], List[str]]:
    """Extraheert robuust geldige ChatML JSONL-objecten, ook uit markdown codeblocks."""
    records: List[Dict[str, Any]] = []
    warnings: List[str] = []

    cleaned = re.sub(r"```(?:jsonl|json)?", "", raw_text, flags=re.IGNORECASE).replace("```", "")

    candidates: List[str] = []
    for line in cleaned.splitlines():
        s = line.strip()
        if s.startswith("{") and s.endswith("}"):
            candidates.append(s)

    if not candidates:
        for match in re.finditer(r"\{.*?\}(?=\s*(?:\{|$))", cleaned, flags=re.DOTALL):
            candidates.append(match.group(0))

    for idx, cand in enumerate(candidates, start=1):
        try:
            obj = json.loads(cand)
        except Exception:
            warnings.append(f"Regel {idx}: ongeldige JSON overgeslagen.")
            continue

        msgs = obj.get("messages")
        if not isinstance(msgs, list) or len(msgs) < 2:
            warnings.append(f"Regel {idx}: mist geldige 'messages' array.")
            continue

        roles = {m.get("role"): str(m.get("content") or "").strip() for m in msgs if isinstance(m, dict)}
        if not roles.get("user") or not roles.get("assistant"):
            warnings.append(f"Regel {idx}: lege user of assistant tekst.")
            continue

        combined = f"{roles.get('system', '')} {roles['user']} {roles['assistant']}"
        blocked = contains_blocked_terms(combined)
        if blocked:
            warnings.append(f"Regel {idx}: geweigerd door Guideline 1.4.3 filter ('{blocked}').")
            continue

        records.append({
            "messages": [
                {
                    "role": "system",
                    "content": roles.get("system")
                    or "Je bent MycoMesh Co-Pilot voor culinaire en medicinale teelt. Respecteer Pi veiligheidsinterlocks en geef compact, praktisch labadvies.",
                },
                {"role": "user", "content": roles["user"]},
                {"role": "assistant", "content": roles["assistant"]},
            ]
        })

    return records, warnings


def extract_code_snippet(raw_text: str, language: str = "python") -> str:
    m = re.search(r"```(?:python|swift|py)?\s*\n(.*?)```", raw_text, flags=re.DOTALL | re.IGNORECASE)
    if m:
        return m.group(1).strip() + "\n"
    return raw_text.strip() + "\n"


def deduplicate_and_append(records: List[Dict[str, Any]], dest_path: str) -> Tuple[int, int]:
    os.makedirs(os.path.dirname(dest_path), exist_ok=True)
    seen_hashes = set()
    existing: List[Dict[str, Any]] = []

    if os.path.exists(dest_path):
        with open(dest_path, "r", encoding="utf-8") as f:
            for line in f:
                s = line.strip()
                if not s:
                    continue
                try:
                    obj = json.loads(s)
                    existing.append(obj)
                    user_msg = next((m.get("content", "") for m in obj.get("messages", []) if m.get("role") == "user"), "")
                    h = hashlib.sha256(user_msg.strip().lower().encode("utf-8")).hexdigest()
                    seen_hashes.add(h)
                except Exception:
                    pass

    added = 0
    for rec in records:
        user_msg = next((m.get("content", "") for m in rec.get("messages", []) if m.get("role") == "user"), "")
        h = hashlib.sha256(user_msg.strip().lower().encode("utf-8")).hexdigest()
        if h in seen_hashes:
            continue
        seen_hashes.add(h)
        existing.append(rec)
        added += 1

    tmp = dest_path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        for item in existing:
            f.write(json.dumps(item, ensure_ascii=False) + "\n")
    os.replace(tmp, dest_path)
    return added, len(existing)


def rebuild_merged_train_valid() -> Tuple[int, int]:
    all_rows: List[Dict[str, Any]] = []
    seen = set()

    for path in [TRAIN_FILE, VALID_FILE, CORPUS_FILE]:
        if not os.path.exists(path):
            continue
        with open(path, "r", encoding="utf-8") as f:
            for line in f:
                s = line.strip()
                if not s:
                    continue
                try:
                    obj = json.loads(s)
                    user_msg = next((m.get("content", "") for m in obj.get("messages", []) if m.get("role") == "user"), "")
                    h = hashlib.sha256(user_msg.strip().lower().encode("utf-8")).hexdigest()
                    if h not in seen:
                        seen.add(h)
                        all_rows.append(obj)
                except Exception:
                    pass

    if not all_rows:
        return 0, 0

    split_idx = max(1, int(len(all_rows) * 0.85))
    train_items = all_rows[:split_idx]
    valid_items = all_rows[split_idx:] or all_rows[-1:]

    for p, subset in [(TRAIN_FILE, train_items), (VALID_FILE, valid_items)]:
        with open(p, "w", encoding="utf-8") as f:
            for r in subset:
                f.write(json.dumps(r, ensure_ascii=False) + "\n")

    return len(train_items), len(valid_items)


def list_extensions() -> List[Dict[str, Any]]:
    items: List[Dict[str, Any]] = []
    if not os.path.exists(EXTENSIONS_DIR):
        return items
    for fname in sorted(os.listdir(EXTENSIONS_DIR), reverse=True):
        if fname.startswith("."):
            continue
        fpath = os.path.join(EXTENSIONS_DIR, fname)
        if not os.path.isfile(fpath):
            continue
        try:
            with open(fpath, "r", encoding="utf-8") as f:
                content = f.read()
            items.append({
                "filename": fname,
                "path": fpath,
                "size_bytes": len(content.encode("utf-8")),
                "lines": len(content.splitlines()),
                "preview": "\n".join(content.splitlines()[:18]),
                "content": content,
            })
        except Exception:
            pass
    return items


def get_live_environment_status(pi_host: str = DEFAULT_PI_HOST, ollama_url: str = "http://localhost:11434") -> Dict[str, Any]:
    pi_info: Dict[str, Any] = {"online": False, "host": pi_host, "online_nodes": 0, "insights": 0, "readiness_pct": 0}
    try:
        req = urllib.request.Request(
            f"http://{pi_host}:8088/api/mesh/context",
            headers={"User-Agent": MYCOLAB_UA},
        )
        with urllib.request.urlopen(req, timeout=1.5) as resp:
            ctx = json.loads(resp.read().decode("utf-8"))
            if ctx.get("success"):
                pi_info["online"] = True
                pi_info["insights"] = len(ctx.get("recent_insights") or [])
                pi_info["readiness_pct"] = ctx.get("phase2_readiness_pct") or 0
                pi_info["sensor"] = ctx.get("sensor")
        req2 = urllib.request.Request(
            f"http://{pi_host}:8088/api/mesh/nodes",
            headers={"User-Agent": MYCOLAB_UA},
        )
        with urllib.request.urlopen(req2, timeout=1.5) as resp2:
            nd = json.loads(resp2.read().decode("utf-8"))
            pi_info["online_nodes"] = len([n for n in (nd.get("nodes") or []) if n.get("is_online")])
    except Exception:
        pass

    ollama_info: Dict[str, Any] = {"online": False, "url": ollama_url, "models": []}
    try:
        with urllib.request.urlopen(f"{ollama_url.rstrip('/')}/api/tags", timeout=1.2) as resp:
            tags = json.loads(resp.read().decode("utf-8"))
            ollama_info["online"] = True
            ollama_info["models"] = [m.get("name") for m in (tags.get("models") or []) if m.get("name")]
    except Exception:
        pass

    model_info: Dict[str, Any] = {
        "weights_ready": os.path.exists(WEIGHTS_FILE),
        "coreml_ready": os.path.exists(COREML_PKG),
        "mae_pct": None,
        "training_samples": 0,
    }
    if os.path.exists(WEIGHTS_FILE):
        try:
            with open(WEIGHTS_FILE, "r", encoding="utf-8") as f:
                w = json.load(f)
            model_info["mae_pct"] = w.get("mae_pct")
            model_info["training_samples"] = w.get("training_samples", 0)
        except Exception:
            pass

    return {"pi": pi_info, "ollama": ollama_info, "model": model_info}


def get_forge_overview(include_live_env: bool = False) -> Dict[str, Any]:
    state = load_state()
    done = set(state.get("completed") or [])
    runs = state.get("runs") or []

    task_contributors: Dict[str, List[str]] = {}
    for r in runs:
        tid = str(r.get("task_id") or "")
        ai = str(r.get("source_ai") or "")
        if tid and ai:
            task_contributors.setdefault(tid, [])
            if ai not in task_contributors[tid]:
                task_contributors[tid].append(ai)

    corpus_count = sum(1 for _ in open(CORPUS_FILE, encoding="utf-8")) if os.path.exists(CORPUS_FILE) else 0
    eval_count = sum(1 for _ in open(EVAL_FILE, encoding="utf-8")) if os.path.exists(EVAL_FILE) else 0
    train_count = sum(1 for _ in open(TRAIN_FILE, encoding="utf-8")) if os.path.exists(TRAIN_FILE) else 0
    valid_count = sum(1 for _ in open(VALID_FILE, encoding="utf-8")) if os.path.exists(VALID_FILE) else 0

    tasks_out = []
    for t in FORGE_TASKS:
        item = dict(t)
        item["completed"] = t["id"] in done
        item["contributors"] = task_contributors.get(t["id"], [])
        tasks_out.append(item)

    nxt = pick_next_task(state)
    result: Dict[str, Any] = {
        "tasks": tasks_out,
        "next_task_id": nxt["id"] if nxt else None,
        "completed_count": len(done),
        "total_tasks": len(FORGE_TASKS),
        "counts": {
            "train": train_count,
            "valid": valid_count,
            "corpus": corpus_count,
            "eval": eval_count,
            "extensions": len(list_extensions()),
        },
        "ai_profiles": AI_PROFILES,
        "recent_runs": list(reversed(runs[-15:])),
        "extensions": [
            {k: v for k, v in ext.items() if k != "content"}
            for ext in list_extensions()
        ],
    }
    if include_live_env:
        result["env"] = get_live_environment_status()
    return result


def ingest_text(
    raw_text: str,
    task_id: Optional[str] = None,
    ai_name: Optional[str] = None,
    custom_kind: Optional[str] = None,
    custom_language: str = "python",
) -> Dict[str, Any]:
    state = load_state()
    tid = task_id or state.get("active_task_id")
    is_custom = tid == "CUSTOM"
    task = None if is_custom else (pick_next_task(state, task_id=tid) if tid else None)

    eff_kind = (custom_kind if is_custom else (task.get("kind") if task else "jsonl")) or "jsonl"
    eff_lang = (custom_language if is_custom else (task.get("language") if task else "python")) or "python"

    if eff_kind == "code":
        blocked = contains_blocked_terms(raw_text)
        if blocked:
            return {"success": False, "error": f"Geweigerd door Guideline 1.4.3 filter ('{blocked}')."}
        ext = "swift" if eff_lang == "swift" else "py"
        code = extract_code_snippet(raw_text, eff_lang)
        if len(code.strip()) < 20:
            return {"success": False, "error": "Geen bruikbare code gevonden in de plaktekst."}
        os.makedirs(EXTENSIONS_DIR, exist_ok=True)
        prefix = tid if (tid and tid != "CUSTOM") else "CUSTOM"
        dest_file = os.path.join(EXTENSIONS_DIR, f"{prefix}_{int(time.time())}.{ext}")
        with open(dest_file, "w", encoding="utf-8") as f:
            f.write(code)
        if not is_custom and tid and tid not in (state.get("completed") or []):
            state.setdefault("completed", []).append(tid)
        state.setdefault("runs", []).append({
            "timestamp": time.time(),
            "task_id": tid or "CUSTOM",
            "source_ai": ai_name or state.get("active_ai") or "external_free_ai",
            "parsed": 1,
            "added_unique": 1,
            "artifact_path": dest_file,
        })
        save_state(state)
        return {
            "success": True,
            "kind": "code",
            "saved_path": dest_file,
            "parsed": 1,
            "added_unique": 1,
            "warnings": [],
            "overview": get_forge_overview(),
        }

    dest = EVAL_FILE if eff_kind == "eval" else CORPUS_FILE
    records, warnings = extract_valid_chatml_records(raw_text)
    if not records:
        return {
            "success": False,
            "error": "Geen geldige ChatML JSONL-regels gevonden in je plaktekst.",
            "warnings": warnings,
        }

    added, total_dest = deduplicate_and_append(records, dest)
    tr_n, va_n = rebuild_merged_train_valid()

    if not is_custom and tid and tid not in (state.get("completed") or []):
        state.setdefault("completed", []).append(tid)
    state.setdefault("runs", []).append({
        "timestamp": time.time(),
        "task_id": tid or "manual",
        "source_ai": ai_name or state.get("active_ai") or "external_free_ai",
        "parsed": len(records),
        "added_unique": added,
    })
    save_state(state)

    return {
        "success": True,
        "kind": eff_kind,
        "dest_file": dest,
        "parsed": len(records),
        "added_unique": added,
        "total_dest": total_dest,
        "train_count": tr_n,
        "valid_count": va_n,
        "warnings": warnings,
        "overview": get_forge_overview(),
    }


def run_ollama_for_task(
    model: str = "qwen3.5:4b",
    endpoint: str = "http://localhost:11434",
    task_id: Optional[str] = None,
    custom_topic: Optional[str] = None,
    custom_kind: str = "jsonl",
    custom_language: str = "python",
) -> Dict[str, Any]:
    state = load_state()
    if custom_topic and custom_topic.strip():
        prompt = build_custom_prompt(custom_topic, "ollama", kind=custom_kind, language=custom_language)
        eff_tid = "CUSTOM"
    else:
        task = pick_next_task(state, task_id=task_id)
        if not task:
            return {"success": False, "error": "Geen openstaande taak gevonden."}
        prompt = build_prompt_for_task(task, "ollama")
        eff_tid = task["id"]

    payload = json.dumps({
        "model": model,
        "prompt": prompt,
        "stream": False,
        "options": {"temperature": 0.3, "num_predict": 1600},
    }).encode("utf-8")
    req = urllib.request.Request(
        f"{endpoint.rstrip('/')}/api/generate",
        data=payload,
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=120.0) as resp:
            data = json.loads(resp.read().decode("utf-8"))
            output_text = str(data.get("response") or "")
    except Exception as e:
        return {"success": False, "error": f"Lokale Ollama niet bereikbaar op {endpoint} ({e}). Open Ollama.app even op je Mac."}

    os.makedirs(FORGE_DIR, exist_ok=True)
    with open(os.path.join(FORGE_DIR, f"ollama_{eff_tid}_raw.txt"), "w", encoding="utf-8") as f:
        f.write(output_text)

    res = ingest_text(
        output_text,
        task_id=eff_tid,
        ai_name=f"ollama:{model}",
        custom_kind=custom_kind,
        custom_language=custom_language,
    )
    res["raw_output"] = output_text
    return res


def cmd_status():
    ov = get_forge_overview()
    print(f"\n=== MycoAI Task Forge Status ({ov['completed_count']}/{ov['total_tasks']} taken afgerond) ===")
    c = ov["counts"]
    print(f"Dataset totaal: train.jsonl={c['train']}, valid.jsonl={c['valid']}, forge_corpus.jsonl={c['corpus']}, eval.jsonl={c['eval']}, extensions={c['extensions']}\n")
    for t in ov["tasks"]:
        mark = "[x]" if t["completed"] else "[ ]"
        print(f"  {mark} {t['id']} ({t['recommended_ai']:7s} | {t['kind']:5s}) — {t['title']}")
    if ov["next_task_id"]:
        nxt = next(t for t in ov["tasks"] if t["id"] == ov["next_task_id"])
        print(f"\nVolgende taak: {nxt['id']} -> python3 MeshAITraining/ai_task_forge.py next --ai {nxt['recommended_ai']} --copy")
    print("Visuele Web Studio: python3 MeshAITraining/forge_studio.py\n")


def cmd_next(ai_key: Optional[str], task_id: Optional[str], copy_clip: bool):
    state = load_state()
    task = pick_next_task(state, task_id=task_id)
    if not task:
        print("[Forge] Alle taken in de backlog zijn al voltooid (of taak-ID niet gevonden).")
        return

    chosen_ai = (ai_key or task["recommended_ai"]).lower()
    if chosen_ai not in AI_PROFILES:
        chosen_ai = "chatgpt"

    prompt = build_prompt_for_task(task, chosen_ai)
    os.makedirs(FORGE_DIR, exist_ok=True)
    with open(ACTIVE_PROMPT_FILE, "w", encoding="utf-8") as f:
        f.write(prompt)

    state["active_task_id"] = task["id"]
    state["active_ai"] = chosen_ai
    save_state(state)

    if copy_clip:
        try:
            subprocess.run(["pbcopy"], input=prompt.encode("utf-8"), check=True)
            print(f"[Forge] Taak {task['id']} ({AI_PROFILES[chosen_ai]['label']}) gekopieerd naar klembord!")
        except Exception as e:
            print(f"[Forge] Kon niet naar klembord kopiëren ({e}); opgeslagen in {ACTIVE_PROMPT_FILE}")
    else:
        print(prompt)
        print(f"\n--- Opgeslagen in {ACTIVE_PROMPT_FILE} ---")

    print(f"Plak het antwoord daarna terug met: python3 MeshAITraining/ai_task_forge.py ingest --from-clipboard --task {task['id']}")


def cmd_ingest(input_file: Optional[str], from_clipboard: bool, task_id: Optional[str], ai_name: Optional[str]):
    if from_clipboard:
        raw = subprocess.check_output(["pbpaste"]).decode("utf-8", errors="replace")
    elif input_file:
        with open(input_file, "r", encoding="utf-8") as f:
            raw = f.read()
    else:
        raise SystemExit("Geef een bestandspad op of gebruik --from-clipboard")

    res = ingest_text(raw, task_id=task_id, ai_name=ai_name)
    for w in res.get("warnings") or []:
        print(f"  [Waarschuwing] {w}")
    if not res.get("success"):
        print(f"[Forge] Fout: {res.get('error')}")
        return
    if res.get("kind") == "code":
        print(f"[Forge] Code-bouwsteen opgeslagen in: {res.get('saved_path')}")
    else:
        print(f"[Forge] Succes! {res['parsed']} gevalideerd, {res['added_unique']} nieuw toegevoegd -> {res['dest_file']}")
        print(f"[Forge] Samengevoegde dataset: train.jsonl={res['train_count']}, valid.jsonl={res['valid_count']}")


def main():
    parser = argparse.ArgumentParser(description="MycoAI Task Forge — Bouw je eigen AI via gratis AI micro-taken")
    sub = parser.add_subparsers(dest="cmd", required=True)

    sub.add_parser("status", help="Toon voortgang en dataset-omvang")

    p_next = sub.add_parser("next", help="Genereer de volgende hapklare prompt")
    p_next.add_argument("--ai", choices=list(AI_PROFILES.keys()), default=None)
    p_next.add_argument("--task", default=None)
    p_next.add_argument("--copy", action="store_true", help="Kopieer direct naar macOS klembord")

    p_in = sub.add_parser("ingest", help="Valideer en voeg AI-output toe aan eigen dataset")
    p_in.add_argument("file", nargs="?", default=None)
    p_in.add_argument("--from-clipboard", action="store_true")
    p_in.add_argument("--task", default=None)
    p_in.add_argument("--ai", default=None)

    p_ol = sub.add_parser("run-ollama", help="Laat lokale Ollama taak direct uitvoeren")
    p_ol.add_argument("--model", default="qwen3.5:4b")
    p_ol.add_argument("--url", default="http://localhost:11434")
    p_ol.add_argument("--task", default=None)

    args = parser.parse_args()

    if args.cmd == "status":
        cmd_status()
    elif args.cmd == "next":
        cmd_next(args.ai, args.task, args.copy)
    elif args.cmd == "ingest":
        cmd_ingest(args.file, args.from_clipboard, args.task, args.ai)
    elif args.cmd == "run-ollama":
        res = run_ollama_for_task(model=args.model, endpoint=args.url, task_id=args.task)
        if not res.get("success"):
            print(f"[Forge] Fout: {res.get('error')}")
        else:
            print(f"[Forge] Ollama klaar! {res.get('added_unique')} nieuwe voorbeelden toegevoegd.")


if __name__ == "__main__":
    main()
