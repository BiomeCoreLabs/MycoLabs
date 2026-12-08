#!/usr/bin/env python3
"""
MycoMesh Sovereign Dataset Builder (100% Lokaal)
=================================================
Bouwt `dataset/chamber_samples.csv`, `dataset/train.jsonl` en `dataset/valid.jsonl` op basis van:
1. Echte kweekruimte-ervaringen (`PiServer/mesh_experiences.json` of live `GET /api/mesh/history`)
2. Culinaire & medicinale mycologie-presets (Guideline 1.4.3 compliant)
3. Samengevoegde kennis uit de Multi-AI Task Forge (`dataset/forge_corpus.jsonl`)
4. Optionele lokale Ollama Teacher-distillatie (`qwen3.5:4b` op http://localhost:11434)
"""

import argparse
import csv
import hashlib
import json
import math
import os
import urllib.request
from typing import Any, Dict, List, Optional

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT_DIR = os.path.dirname(BASE_DIR)
OUT_DIR = os.path.join(BASE_DIR, "dataset")
DEFAULT_EXP_FILE = os.path.join(ROOT_DIR, "PiServer", "mesh_experiences.json")
FORGE_CORPUS_FILE = os.path.join(OUT_DIR, "forge_corpus.jsonl")
MYCOLAB_UA = "MycoLab/1.0 CFNetwork/1568 Darwin/24.0"

CULINARY_MEDICINAL_SPECIES = [
    {
        "species": "Pleurotus ostreatus (Oesterzwam)",
        "colonization_temp_c": 23.0,
        "fruiting_temp_c": 17.5,
        "fruiting_rh_pct": 90.0,
        "fae_note": "Hoge FAE-behoefte tijdens vruchtzetting voorkomt langgerekte stelen.",
    },
    {
        "species": "Hericium erinaceus (Pruikzwam / Lion's Mane)",
        "colonization_temp_c": 22.0,
        "fruiting_temp_c": 18.5,
        "fruiting_rh_pct": 92.0,
        "fae_note": "Stabiele hoge RV (90-94%) met zachte circulatie en mist-lockout voor fijne stekels.",
    },
    {
        "species": "Lentinula edodes (Shiitake)",
        "colonization_temp_c": 23.5,
        "fruiting_temp_c": 16.5,
        "fruiting_rh_pct": 88.0,
        "fae_note": "Matige koelingsprikkel + 85-90% RV stimuleert gelijkmatige vruchtzetting.",
    },
    {
        "species": "Ganoderma lucidum (Reishi)",
        "colonization_temp_c": 25.0,
        "fruiting_temp_c": 24.0,
        "fruiting_rh_pct": 90.0,
        "fae_note": "Warmere teeltkamer; lichtere FAE geeft gewei-vorming, hogere FAE geeft waaiers.",
    },
]


def load_experiences(pi_host: Optional[str], pi_port: int, local_file: str) -> List[Dict[str, Any]]:
    if pi_host:
        url = f"http://{pi_host}:{pi_port}/api/mesh/history?limit=300"
        try:
            req = urllib.request.Request(url, headers={"User-Agent": MYCOLAB_UA})
            with urllib.request.urlopen(req, timeout=4.0) as resp:
                data = json.loads(resp.read().decode("utf-8"))
                exps = data.get("experiences") or []
                if isinstance(exps, list):
                    print(f"[Dataset] {len(exps)} echte events opgehaald van Pi ({pi_host}).")
                    return exps
        except Exception as e:
            print(f"[Dataset] Pi niet bereikbaar op {pi_host}:{pi_port} ({e}); val terug op lokaal bestand.")

    if os.path.exists(local_file):
        try:
            with open(local_file, "r", encoding="utf-8") as f:
                raw = json.load(f)
                if isinstance(raw, list):
                    print(f"[Dataset] {len(raw)} events geladen uit {local_file}.")
                    return raw
        except Exception as e:
            print(f"[Dataset] Kon {local_file} niet lezen: {e}")

    print("[Dataset] Nog geen lokale mesh_experiences gevonden; gebruik deterministische basis-fysica.")
    return []


def compute_vpd(temp_c: float, rh_pct: float) -> float:
    svp = 0.6108 * math.exp((17.27 * temp_c) / (temp_c + 237.3))
    return round(max(0.0, svp * (1.0 - rh_pct / 100.0)), 3)


def build_tabular_rows(experiences: List[Dict[str, Any]]) -> List[Dict[str, Any]]:
    rows: List[Dict[str, Any]] = []
    for e in experiences:
        if e.get("device_type") != "Humidifier":
            continue
        hum = e.get("humidity_pct")
        temp = e.get("temp_c")
        delta = e.get("humidity_delta_pct")
        rate = e.get("rate_pct_per_min")
        if isinstance(hum, (int, float)) and isinstance(temp, (int, float)) and isinstance(delta, (int, float)):
            rows.append({
                "humidity_pct": round(float(hum), 2),
                "temp_c": round(float(temp), 2),
                "target_humidity_pct": 90.0,
                "humidifier_rate_pct_per_min": round(float(rate) if isinstance(rate, (int, float)) else (float(delta) / 3.0), 3),
                "fae_rate_pct_per_min": -1.2,
                "predicted_delta_pct": round(float(delta), 3),
                "source": "real_pi_telemetry",
            })

    if len(rows) < 25:
        for rh in [72.0, 76.0, 80.0, 83.0, 86.0, 88.5, 91.0, 93.0]:
            for temp in [17.5, 20.0, 22.5]:
                gap = max(0.0, 90.0 - rh)
                est_delta = round(min(8.5, max(0.6, gap * 0.48 + 1.4 - max(0.0, (rh - 89.0) * 0.3))), 3)
                rows.append({
                    "humidity_pct": rh,
                    "temp_c": temp,
                    "target_humidity_pct": 90.0,
                    "humidifier_rate_pct_per_min": 1.6,
                    "fae_rate_pct_per_min": -1.2,
                    "predicted_delta_pct": est_delta,
                    "source": "physics_prior",
                })
    return rows


def ask_ollama_teacher(prompt: str, model: str, endpoint: str) -> Optional[str]:
    payload = json.dumps({
        "model": model,
        "prompt": prompt,
        "stream": False,
        "options": {"temperature": 0.2, "num_predict": 220},
    }).encode("utf-8")
    req = urllib.request.Request(
        f"{endpoint.rstrip('/')}/api/generate",
        data=payload,
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=25.0) as resp:
            data = json.loads(resp.read().decode("utf-8"))
            txt = (data.get("response") or "").strip()
            return txt if txt else None
    except Exception:
        return None


def build_chatml_examples(
    experiences: List[Dict[str, Any]],
    use_ollama: bool,
    ollama_model: str,
    ollama_url: str,
) -> List[Dict[str, Any]]:
    sys_msg = (
        "Je bent MycoMesh Co-Pilot, een 100% lokale assistent voor culinaire en medicinale paddenstoelenteelt. "
        "Respecteer altijd de Raspberry Pi hardware-interlocks (2 min mist-lockout voor FAE) en geef beknopte klimaatadviezen."
    )
    examples: List[Dict[str, Any]] = []

    for e in experiences[-80:]:
        hum = e.get("humidity_pct")
        temp = e.get("temp_c")
        dtype = e.get("device_type") or "Climate"
        action = e.get("action") or "ON"
        delta = e.get("humidity_delta_pct")
        if not isinstance(hum, (int, float)):
            continue
        t_val = float(temp) if isinstance(temp, (int, float)) else 21.0
        vpd = e.get("vpd_kpa") or compute_vpd(t_val, float(hum))
        user_txt = (
            f"Tentstatus: RV {float(hum):.1f}%, Temp {t_val:.1f}°C, VPD {vpd} kPa. "
            f"Actie op {dtype}: {action} (trigger: {e.get('trigger', 'Autopilot')}). Wat is het verwachte effect?"
        )
        if isinstance(delta, (int, float)):
            assistant_txt = (
                f"Gemeten effect voor {dtype} ({action}): {float(delta):+.1f}% RV verschuiving. "
                f"Houd bij bevochtiging de 120s nevel-neerslag lockout actief voordat FAE start."
            )
        else:
            assistant_txt = (
                f"{dtype} -> {action} geregistreerd bij {float(hum):.1f}% RV en {vpd} kPa VPD. "
                f"Bewaak nevel-lockout en vergelijk met doel-RV van 90%."
            )
        examples.append({
            "messages": [
                {"role": "system", "content": sys_msg},
                {"role": "user", "content": user_txt},
                {"role": "assistant", "content": assistant_txt},
            ]
        })

    for sp in CULINARY_MEDICINAL_SPECIES:
        for rh_offset, scenario in [(-7.5, "te laag"), (0.5, "optimaal"), (5.0, "te hoog / mistoverschot")]:
            cur_rh = round(sp["fruiting_rh_pct"] + rh_offset, 1)
            cur_t = sp["fruiting_temp_c"]
            vpd = compute_vpd(cur_t, cur_rh)
            user_txt = (
                f"Soort: {sp['species']}. Fase: Fruiting. Huidige RV={cur_rh}% (doel {sp['fruiting_rh_pct']:.0f}%), "
                f"Temp={cur_t}°C, VPD={vpd} kPa ({scenario}). Welk Co-Pilot advies geef je?"
            )
            fallback_ans = (
                f"Voor {sp['species']} in fruiting bij {cur_rh}% RV ({scenario}): "
                + (
                    "start korte bevochtiging (~3 min) en houd FAE 2 min vergrendeld na mist. "
                    if rh_offset < -3.0
                    else (
                        "activeer korte FAE-puls om overtollige nevel/CO2 af te voeren. "
                        if rh_offset > 3.0
                        else "klimaat binnen streefbandbreedte; handhaaf huidige regelcyclus. "
                    )
                )
                + sp["fae_note"]
            )
            ans = None
            if use_ollama:
                teacher_prompt = (
                    "Beantwoord in maximaal 2 korte Nederlandse zinnen als kweekkamer Co-Pilot "
                    "(alleen culinaire/medicinale paddenstoelen, respecteer 2 min mist-FAE lockout).\n" + user_txt
                )
                ans = ask_ollama_teacher(teacher_prompt, ollama_model, ollama_url)
            examples.append({
                "messages": [
                    {"role": "system", "content": sys_msg},
                    {"role": "user", "content": user_txt},
                    {"role": "assistant", "content": ans or fallback_ans},
                ]
            })

    return examples


def load_forge_corpus_examples() -> List[Dict[str, Any]]:
    rows: List[Dict[str, Any]] = []
    if not os.path.exists(FORGE_CORPUS_FILE):
        return rows
    with open(FORGE_CORPUS_FILE, "r", encoding="utf-8") as f:
        for line in f:
            s = line.strip()
            if not s:
                continue
            try:
                obj = json.loads(s)
                if isinstance(obj.get("messages"), list):
                    rows.append(obj)
            except Exception:
                pass
    return rows


def deduplicate_examples(rows: List[Dict[str, Any]]) -> List[Dict[str, Any]]:
    seen = set()
    out: List[Dict[str, Any]] = []
    for obj in rows:
        user_msg = next((m.get("content", "") for m in obj.get("messages", []) if m.get("role") == "user"), "")
        h = hashlib.sha256(str(user_msg).strip().lower().encode("utf-8")).hexdigest()
        if h not in seen:
            seen.add(h)
            out.append(obj)
    return out


def main():
    parser = argparse.ArgumentParser(description="Build sovereign local training data for MycoMesh AI")
    parser.add_argument("--pi-host", default=None, help="Optional Raspberry Pi LAN/Tailscale IP")
    parser.add_argument("--pi-port", type=int, default=8088)
    parser.add_argument("--experiences-file", default=DEFAULT_EXP_FILE)
    parser.add_argument("--use-ollama-teacher", action="store_true", help="Use local Ollama teacher model")
    parser.add_argument("--ollama-model", default="qwen3.5:4b")
    parser.add_argument("--ollama-url", default="http://localhost:11434")
    args = parser.parse_args()

    os.makedirs(OUT_DIR, exist_ok=True)
    experiences = load_experiences(args.pi_host, args.pi_port, args.experiences_file)
    tabular = build_tabular_rows(experiences)

    csv_path = os.path.join(OUT_DIR, "chamber_samples.csv")
    fieldnames = [
        "humidity_pct",
        "temp_c",
        "target_humidity_pct",
        "humidifier_rate_pct_per_min",
        "fae_rate_pct_per_min",
        "predicted_delta_pct",
        "source",
    ]
    with open(csv_path, "w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(tabular)

    base_examples = build_chatml_examples(
        experiences,
        use_ollama=args.use_ollama_teacher,
        ollama_model=args.ollama_model,
        ollama_url=args.ollama_url,
    )
    forge_examples = load_forge_corpus_examples()
    examples = deduplicate_examples(base_examples + forge_examples)

    split_idx = max(1, int(len(examples) * 0.85))
    train_items = examples[:split_idx]
    valid_items = examples[split_idx:] or examples[-1:]

    for name, subset in [("train.jsonl", train_items), ("valid.jsonl", valid_items)]:
        p = os.path.join(OUT_DIR, name)
        with open(p, "w", encoding="utf-8") as f:
            for row in subset:
                f.write(json.dumps(row, ensure_ascii=False) + "\n")

    print(f"[Dataset] Klaar! {len(tabular)} CSV-rijen -> {csv_path}")
    print(f"[Dataset] Basis={len(base_examples)} + Forge={len(forge_examples)} -> Train={len(train_items)}, Valid={len(valid_items)} in {OUT_DIR}")


if __name__ == "__main__":
    main()
