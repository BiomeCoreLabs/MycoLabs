#!/usr/bin/env python3
"""
MycoAI Task Forge — Multi-AI Micro-Task Generator & Knowledge Merger
=====================================================================
Maakt van elke gratis AI (Gemini, ChatGPT, Claude, Grok) of je eigen lokale
Ollama (`qwen3.5:4b`) een gerichte werker die één hapklare deeltaak uitvoert.
Elke output wordt gevalideerd (JSON-schema + App Store Guideline 1.4.3 check
+ deduplicatie) en samengevoegd tot één 100% eigen sovereign trainingsdataset.

Gebruik:
  python3 MeshAITraining/ai_task_forge.py status
  python3 MeshAITraining/ai_task_forge.py next --ai chatgpt --copy
  python3 MeshAITraining/ai_task_forge.py ingest --from-clipboard
  python3 MeshAITraining/ai_task_forge.py ingest pad/naar/output.txt
  python3 MeshAITraining/ai_task_forge.py run-ollama --model qwen3.5:4b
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
FORGE_DIR = os.path.join(BASE_DIR, "forge")
STATE_FILE = os.path.join(FORGE_DIR, "forge_state.json")
ACTIVE_PROMPT_FILE = os.path.join(FORGE_DIR, "active_prompt.txt")
CORPUS_FILE = os.path.join(DATASET_DIR, "forge_corpus.jsonl")
EVAL_FILE = os.path.join(DATASET_DIR, "eval.jsonl")
TRAIN_FILE = os.path.join(DATASET_DIR, "train.jsonl")
VALID_FILE = os.path.join(DATASET_DIR, "valid.jsonl")
EXP_FILE = os.path.join(ROOT_DIR, "PiServer", "mesh_experiences.json")

# Strikt culinaire & medicinale compliance (Guideline 1.4.3)
BLOCKED_TERMS = [
    "psilocybin", "psilocin", "psilocybe", "cubensis", "magic mushroom",
    "paddo", "hallucinog", "psychedelic", "psychedelisch", "trippen",
    "b+", "golden teacher", "penis envy", "liberty cap",
]

AI_PROFILES = {
    "chatgpt": {
        "label": "ChatGPT (Gratis)",
        "style_hint": "Werk beknopt en strikt volgens het gevraagde JSONL-formaat zonder extra uitleg vooraf of achteraf.",
        "batch_size": 12,
    },
    "gemini": {
        "label": "Google Gemini (Gratis)",
        "style_hint": "Gebruik je grote context om veel variatie in temperatuur, RV en VPD aan te brengen binnen één JSONL-blok.",
        "batch_size": 15,
    },
    "claude": {
        "label": "Claude (Gratis)",
        "style_hint": "Lever natuurlijk, precies Nederlands/Engels laboratoriumadvies met scherpe aandacht voor veiligheidsinterlocks.",
        "batch_size": 12,
    },
    "grok": {
        "label": "Grok (Gratis)",
        "style_hint": "Bedenk creatieve maar fysisch realistische randgevallen uit een echte kweekkamer.",
        "batch_size": 10,
    },
    "ollama": {
        "label": "Lokale Ollama (qwen3.5:4b)",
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
        "title": "Pruikzwam / Lion's Mane (Hericium erinaceus) Vocht & Sporen/Stekels",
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
        "focus": "Zet recente echte schakelacties en RV-delta's uit PiServer/mesh_experiences.json om in scherpe kweekkamer-adviezen.",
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


def load_recent_pi_telemetry_snippet() -> str:
    if not os.path.exists(EXP_FILE):
        return "(Nog geen live mesh_experiences.json aanwezig; gebruik realistische kweekkamerwaarden: RV 78-94%, Temp 16-24°C, Mist +1.6%/min, FAE -1.2%/min.)"
    try:
        with open(EXP_FILE, "r", encoding="utf-8") as f:
            exps = json.load(f)
        if not isinstance(exps, list) or not exps:
            return "(mesh_experiences.json is nog leeg.)"
        sample = exps[-8:]
        return json.dumps(sample, indent=2, ensure_ascii=False)
    except Exception:
        return "(Kon mesh_experiences.json niet lezen.)"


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

    # Strip markdown fences if present
    cleaned = re.sub(r"```(?:jsonl|json)?", "", raw_text, flags=re.IGNORECASE).replace("```", "")

    candidates: List[str] = []
    for line in cleaned.splitlines():
        s = line.strip()
        if s.startswith("{") and s.endswith("}"):
            candidates.append(s)

    # Fallback: try parsing multi-line JSON objects if AI pretty-printed JSON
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


def rebuild_merged_train_valid():
    """Voegt build_dataset output samen met de geïmporteerde forge_corpus.jsonl tot train.jsonl & valid.jsonl."""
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


def cmd_status(state: Dict[str, Any]):
    done = set(state.get("completed") or [])
    total = len(FORGE_TASKS)
    corpus_count = sum(1 for _ in open(CORPUS_FILE, encoding="utf-8")) if os.path.exists(CORPUS_FILE) else 0
    eval_count = sum(1 for _ in open(EVAL_FILE, encoding="utf-8")) if os.path.exists(EVAL_FILE) else 0
    train_count = sum(1 for _ in open(TRAIN_FILE, encoding="utf-8")) if os.path.exists(TRAIN_FILE) else 0

    print(f"\n=== MycoAI Task Forge Status ({len(done)}/{total} taken afgerond) ===")
    print(f"Dataset totaal: train.jsonl={train_count}, forge_corpus.jsonl={corpus_count}, eval.jsonl={eval_count}\n")
    for t in FORGE_TASKS:
        mark = "[x]" if t["id"] in done else "[ ]"
        print(f"  {mark} {t['id']} ({t['recommended_ai']:7s}) — {t['title']}")
    nxt = pick_next_task(state)
    if nxt:
        print(f"\nVolgende taak: {nxt['id']} -> draai: python3 MeshAITraining/ai_task_forge.py next --ai {nxt['recommended_ai']} --copy\n")
    else:
        print("\nAlle geplande Forge-taken zijn afgerond! Klaar voor train_and_export.py.\n")


def cmd_next(state: Dict[str, Any], ai_key: Optional[str], task_id: Optional[str], copy_clip: bool):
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


def cmd_ingest(state: Dict[str, Any], input_file: Optional[str], from_clipboard: bool, task_id: Optional[str], ai_name: Optional[str]):
    if from_clipboard:
        raw = subprocess.check_output(["pbpaste"]).decode("utf-8", errors="replace")
    elif input_file:
        with open(input_file, "r", encoding="utf-8") as f:
            raw = f.read()
    else:
        raise SystemExit("Geef een bestandspad op of gebruik --from-clipboard")

    tid = task_id or state.get("active_task_id")
    task = pick_next_task(state, task_id=tid) if tid else None
    dest = EVAL_FILE if (task and task["kind"] == "eval") else CORPUS_FILE

    records, warnings = extract_valid_chatml_records(raw)
    for w in warnings:
        print(f"  [Waarschuwing] {w}")

    if not records:
        print("[Forge] Geen geldige trainingsregels gevonden in de invoer. Taak blijft open.")
        return

    added, total_dest = deduplicate_and_append(records, dest)
    tr_n, va_n = rebuild_merged_train_valid()

    if tid and tid not in (state.get("completed") or []):
        state.setdefault("completed", []).append(tid)
    state.setdefault("runs", []).append({
        "timestamp": time.time(),
        "task_id": tid or "manual",
        "source_ai": ai_name or state.get("active_ai") or "external_free_ai",
        "parsed": len(records),
        "added_unique": added,
    })
    save_state(state)

    print(f"[Forge] Succes! {len(records)} gevalideerd, {added} nieuw toegevoegd -> {dest} (totaal {total_dest}).")
    print(f"[Forge] Samengevoegde dataset bijgewerkt: train.jsonl={tr_n}, valid.jsonl={va_n}.")


def cmd_run_ollama(state: Dict[str, Any], model: str, endpoint: str, task_id: Optional[str]):
    task = pick_next_task(state, task_id=task_id)
    if not task:
        print("[Forge] Geen openstaande taak gevonden.")
        return

    prompt = build_prompt_for_task(task, "ollama")
    print(f"[Forge] Taak {task['id']} ({task['title']}) wordt lokaal uitgevoerd door Ollama '{model}'...")
    payload = json.dumps({
        "model": model,
        "prompt": prompt,
        "stream": False,
        "options": {"temperature": 0.3, "num_predict": 1400},
    }).encode("utf-8")
    req = urllib.request.Request(
        f"{endpoint.rstrip('/')}/api/generate",
        data=payload,
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=120.0) as resp:
        data = json.loads(resp.read().decode("utf-8"))
        output_text = str(data.get("response") or "")

    out_dump = os.path.join(FORGE_DIR, f"ollama_{task['id']}_raw.txt")
    os.makedirs(FORGE_DIR, exist_ok=True)
    with open(out_dump, "w", encoding="utf-8") as f:
        f.write(output_text)

    cmd_ingest(state, out_dump, False, task["id"], f"ollama:{model}")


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
    state = load_state()

    if args.cmd == "status":
        cmd_status(state)
    elif args.cmd == "next":
        cmd_next(state, args.ai, args.task, args.copy)
    elif args.cmd == "ingest":
        cmd_ingest(state, args.file, args.from_clipboard, args.task, args.ai)
    elif args.cmd == "run-ollama":
        cmd_run_ollama(state, args.model, args.url, args.task)


if __name__ == "__main__":
    main()
