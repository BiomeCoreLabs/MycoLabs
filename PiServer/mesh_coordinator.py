#!/usr/bin/env python3
"""
MycoLab Distributed Mesh AI Coordinator (Raspberry Pi 3B Mainframe)
===================================================================
Ultra-lightweight (< 5 MB RAM) 24/7 coordinator running on the Raspberry Pi 3B:
- Tracks live nodes (Pi 3B, Dedicated Camera iPhone, Personal Monitor iPhone, Galaxy S6 WallPanel Kiosk)
- Respects each device's `is_compute_contributor` toggle, thermal state & Edge AI model status
- Logs real chamber relay + duration + climate experiences (`mesh_experiences.json`)
- Computes real-time tent physics (humidifier %/min, FAE %/min, natural drift %/hr)
- Runs Co-Pilot forecast & agreement scoring alongside the deterministic rule engine
- Serves compact `/api/mesh/context` snapshots for Sovereign Edge AI inference on the Camera iPhone
"""

import os
import json
import math
import time
import threading
from datetime import datetime
from typing import Dict, Any, List, Optional
from fastapi import Body, Request
from fastapi.responses import JSONResponse

_LOCK = threading.Lock()
_NODES: Dict[str, Dict[str, Any]] = {}
_INSIGHTS: List[Dict[str, Any]] = []
_EXPERIENCES: List[Dict[str, Any]] = []
_PENDING_RELAY_EFFECTS: Dict[str, Dict[str, Any]] = {}
_ACTIVE_RUNS: Dict[str, float] = {}
_LAST_RULE_EVAL_TS: float = 0.0
_LAST_RULE_ACTION_KEY: str = ""

_STORAGE_DIR = os.path.dirname(os.path.abspath(__file__))
_CLIMATE_REF: Dict[str, Any] = {}
_HUB_CTX: Dict[str, Any] = {}


def _nodes_path() -> str:
    return os.path.join(_STORAGE_DIR, "mesh_nodes.json")


def _experiences_path() -> str:
    return os.path.join(_STORAGE_DIR, "mesh_experiences.json")


def _insights_path() -> str:
    return os.path.join(_STORAGE_DIR, "mesh_insights.json")


def _atomic_write(path: str, payload: Any):
    tmp = path + ".tmp"
    try:
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(payload, f, indent=2)
        os.replace(tmp, path)
    except Exception:
        pass


def _read_pi_specs() -> Dict[str, Any]:
    cores = os.cpu_count() or 4
    ram_mb = 1024
    try:
        with open("/proc/meminfo", "r", encoding="utf-8") as f:
            for line in f:
                if line.startswith("MemTotal:"):
                    kb = int(line.split()[1])
                    ram_mb = max(256, int(round(kb / 1024.0)))
                    break
    except Exception:
        pass
    return {"cpu_cores": cores, "ram_mb": ram_mb}


def _pi_coordinator_node(hub_ip: str = "192.168.50.115") -> Dict[str, Any]:
    specs = _read_pi_specs()
    return {
        "id": "pi3b-hub-coordinator",
        "device_name": "Raspberry Pi 3B Mainframe",
        "platform_type": "Pi",
        "ip_address": hub_ip,
        "cpu_cores": specs["cpu_cores"],
        "ram_mb": specs["ram_mb"],
        "has_neural_engine": False,
        "neural_engine_cores": 0,
        "is_charging": True,
        "is_online": True,
        "last_seen": time.time(),
        "assigned_role": "24/7 Coordinator, Regelsysteem & Tent-Geheugen",
        "is_coordinator": True,
        "is_compute_contributor": True,
        "is_dedicated_camera": False,
        "thermal_state": "nominal",
        "model_status": "Adaptive Physics + Rule Anchor",
    }


def _load_state():
    global _NODES, _EXPERIENCES, _INSIGHTS
    try:
        if os.path.exists(_nodes_path()):
            with open(_nodes_path(), "r", encoding="utf-8") as f:
                raw = json.load(f)
                if isinstance(raw, dict):
                    _NODES = raw
    except Exception:
        _NODES = {}

    try:
        if os.path.exists(_experiences_path()):
            with open(_experiences_path(), "r", encoding="utf-8") as f:
                raw = json.load(f)
                if isinstance(raw, list):
                    _EXPERIENCES = raw[-300:]
    except Exception:
        _EXPERIENCES = []

    try:
        if os.path.exists(_insights_path()):
            with open(_insights_path(), "r", encoding="utf-8") as f:
                raw = json.load(f)
                if isinstance(raw, list):
                    _INSIGHTS = raw[:40]
    except Exception:
        _INSIGHTS = []


def _compute_chamber_physics() -> Dict[str, Any]:
    with _LOCK:
        exps = list(_EXPERIENCES)

    hum_gains: List[float] = []
    hum_rates: List[float] = []
    fae_drops: List[float] = []
    fae_rates: List[float] = []
    temps: List[float] = []
    hums: List[float] = []
    vpds: List[float] = []

    for e in exps:
        if isinstance(e.get("temp_c"), (int, float)):
            temps.append(float(e["temp_c"]))
        if isinstance(e.get("humidity_pct"), (int, float)):
            hums.append(float(e["humidity_pct"]))
        if isinstance(e.get("vpd_kpa"), (int, float)):
            vpds.append(float(e["vpd_kpa"]))
        delta = e.get("humidity_delta_pct")
        rate = e.get("rate_pct_per_min")
        if isinstance(delta, (int, float)):
            dtype = str(e.get("device_type") or "")
            if dtype == "Humidifier" and delta > -5.0:
                hum_gains.append(float(delta))
                if isinstance(rate, (int, float)) and -2.0 <= rate <= 15.0:
                    hum_rates.append(float(rate))
            elif dtype in ("ExhaustFan", "Fan") and delta < 5.0:
                fae_drops.append(float(delta))
                if isinstance(rate, (int, float)) and -15.0 <= rate <= 2.0:
                    fae_rates.append(float(rate))

    # Estimate natural ambient humidity drift (%/hr) between non-overlapping samples
    drift_rates: List[float] = []
    for i in range(1, len(exps)):
        prev_e = exps[i - 1]
        cur_e = exps[i]
        t0, t1 = prev_e.get("timestamp"), cur_e.get("timestamp")
        h0, h1 = prev_e.get("humidity_pct"), cur_e.get("humidity_pct")
        if (
            isinstance(t0, (int, float))
            and isinstance(t1, (int, float))
            and isinstance(h0, (int, float))
            and isinstance(h1, (int, float))
        ):
            dt_hr = (t1 - t0) / 3600.0
            if 0.25 <= dt_hr <= 4.0 and prev_e.get("action") == "OFF" and cur_e.get("action") == "ON":
                rate_hr = (h1 - h0) / dt_hr
                if -20.0 <= rate_hr <= 20.0:
                    drift_rates.append(rate_hr)

    return {
        "total_experiences": len(exps),
        "humidifier_samples": len(hum_gains),
        "avg_humidifier_delta_pct": round(sum(hum_gains) / len(hum_gains), 2) if hum_gains else None,
        "humidifier_rate_pct_per_min": round(sum(hum_rates) / len(hum_rates), 2) if hum_rates else None,
        "fae_samples": len(fae_drops),
        "avg_fae_delta_pct": round(sum(fae_drops) / len(fae_drops), 2) if fae_drops else None,
        "fae_rate_pct_per_min": round(sum(fae_rates) / len(fae_rates), 2) if fae_rates else None,
        "natural_drift_pct_per_hr": round(sum(drift_rates) / len(drift_rates), 2) if drift_rates else None,
        "avg_temp_c": round(sum(temps) / len(temps), 2) if temps else None,
        "avg_humidity_pct": round(sum(hums) / len(hums), 1) if hums else None,
        "avg_vpd_kpa": round(sum(vpds) / len(vpds), 3) if vpds else None,
    }


def _compute_copilot_summary(stats: Optional[Dict[str, Any]] = None) -> Dict[str, Any]:
    if stats is None:
        stats = _compute_chamber_physics()
    with _LOCK:
        insights = list(_INSIGHTS)

    scores = [int(i.get("agreement_score_pct") or 0) for i in insights if isinstance(i.get("agreement_score_pct"), (int, float))]
    avg_agreement = int(round(sum(scores) / len(scores))) if scores else 0
    total_exp = int(stats.get("total_experiences") or 0)
    outcome_samples = int(stats.get("humidifier_samples") or 0) + int(stats.get("fae_samples") or 0)

    # Readiness requires real logged relay cycles + high agreement across Co-Pilot predictions
    sample_factor = min(1.0, (total_exp / 40.0) * 0.5 + (outcome_samples / 12.0) * 0.5)
    agreement_factor = (avg_agreement / 100.0) if scores else 0.0
    readiness_pct = int(round((sample_factor * 0.65 + agreement_factor * 0.35) * 100.0))
    ready_for_phase2 = (total_exp >= 40 and outcome_samples >= 10 and avg_agreement >= 88)

    return {
        "insights_count": len(insights),
        "avg_agreement_score_pct": avg_agreement,
        "phase2_readiness_pct": max(0, min(100, readiness_pct)),
        "ready_for_phase2": ready_for_phase2,
        "outcome_samples": outcome_samples,
    }


def _safe_hub_snapshot() -> Dict[str, Any]:
    devices = _HUB_CTX.get("devices") or {}
    load_db_fn = _HUB_CTX.get("load_database")
    load_sched_fn = _HUB_CTX.get("load_schedules")

    db_data: Dict[str, Any] = {}
    sched_data: Dict[str, Any] = {}
    try:
        if callable(load_db_fn):
            db_data = load_db_fn() or {}
    except Exception:
        db_data = {}
    try:
        if callable(load_sched_fn):
            sched_data = load_sched_fn() or {}
    except Exception:
        sched_data = {}

    env_cfg = db_data.get("environmentConfig") if isinstance(db_data, dict) else {}
    if not isinstance(env_cfg, dict):
        env_cfg = {}

    humidifier_on = False
    fan_on = False
    light_on = False
    if isinstance(devices, dict):
        for d in devices.values():
            if not isinstance(d, dict):
                continue
            dt = str(d.get("type") or "")
            on = bool(d.get("is_on", False))
            if dt == "Humidifier" and on:
                humidifier_on = True
            elif dt in ("ExhaustFan", "Fan") and on:
                fan_on = True
            elif dt in ("Light", "GrowLight") and on:
                light_on = True

    return {
        "env_cfg": env_cfg,
        "sched_data": sched_data,
        "humidifier_on": humidifier_on,
        "fan_on": fan_on,
        "light_on": light_on,
    }


def compute_copilot_forecast(
    climate_state: Optional[Dict[str, Any]] = None,
    snapshot: Optional[Dict[str, Any]] = None,
    stats: Optional[Dict[str, Any]] = None,
) -> Dict[str, Any]:
    """Computes an explainable, physics-grounded Co-Pilot prediction from current sensors & Pi history."""
    c_state = climate_state if climate_state is not None else _CLIMATE_REF
    snap = snapshot if snapshot is not None else _safe_hub_snapshot()
    physics = stats if stats is not None else _compute_chamber_physics()

    now_ts = time.time()
    latest = c_state.get("latest_reading") or {}
    cur_hum = latest.get("humidity")
    cur_temp = latest.get("temperature")
    reading_ts = latest.get("timestamp")
    sensor_age_sec = round(now_ts - float(reading_ts), 1) if isinstance(reading_ts, (int, float)) else None

    env_cfg = snap.get("env_cfg") or {}
    target_hum = float(env_cfg.get("targetHumidityPct") or latest.get("target_humidity") or 90.0)
    target_temp = float(env_cfg.get("targetTempC") or 22.0)

    lockout_until = float(c_state.get("exhaust_lockout_until") or 0.0)
    lock_remaining_sec = max(0, int(lockout_until - now_ts))
    exhaust_locked = lock_remaining_sec > 0

    humidifier_on = bool(snap.get("humidifier_on", False))
    fan_on = bool(snap.get("fan_on", False))
    light_on = bool(snap.get("light_on", False))

    vpd_kpa = None
    if isinstance(cur_temp, (int, float)) and isinstance(cur_hum, (int, float)) and cur_hum > 0:
        svp = 0.6108 * math.exp((17.27 * float(cur_temp)) / (float(cur_temp) + 237.3))
        vpd_kpa = round(max(0.0, svp * (1.0 - float(cur_hum) / 100.0)), 3)

    hum_rate = physics.get("humidifier_rate_pct_per_min")
    if hum_rate is None or hum_rate <= 0.1:
        hum_rate = 1.6  # sensible tent baseline %/min
    fae_rate = physics.get("fae_rate_pct_per_min")
    if fae_rate is None or fae_rate >= -0.1:
        fae_rate = -1.2  # sensible FAE drop %/min
    drift_hr = physics.get("natural_drift_pct_per_hr")
    if drift_hr is None:
        drift_hr = -1.5

    expected_action = "HOLD"
    recommended_min = 3
    predicted_15m = None
    confidence = 65 + min(30, int(physics.get("total_experiences") or 0))

    if isinstance(cur_hum, (int, float)):
        hum_f = float(cur_hum)
        deficit = target_hum - hum_f

        if humidifier_on:
            predicted_15m = round(min(99.5, hum_f + hum_rate * 5.0), 1)
            if hum_f >= target_hum + 1.0:
                expected_action = "HUMIDIFIER_OFF"
                reason_nl = f"RV ({hum_f:.1f}%) heeft doel ({target_hum:.0f}%) bereikt; bevochtiger kan uit om condens-overshoot te voorkomen."
                reason_en = f"RH ({hum_f:.1f}%) reached target ({target_hum:.0f}%); humidifier can turn OFF to prevent mist overshoot."
            else:
                expected_action = "HUMIDIFIER_ON"
                eta_min = max(1, min(12, int(round(max(0.5, deficit) / hum_rate))))
                recommended_min = eta_min
                reason_nl = f"Bevochtiging actief ({hum_f:.1f}% → {target_hum:.0f}%); geschat +{hum_rate:.1f}%/min (~{eta_min} min resterend)."
                reason_en = f"Humidifying active ({hum_f:.1f}% → {target_hum:.0f}%); est. +{hum_rate:.1f}%/min (~{eta_min} min remaining)."
        elif fan_on:
            predicted_15m = round(max(45.0, hum_f + fae_rate * 4.0), 1)
            if hum_f < target_hum - 7.0:
                expected_action = "FAE_OFF"
                reason_nl = f"RV zakt scherp ({hum_f:.1f}% vs doel {target_hum:.0f}%); FAE afronden om uitdroging substraat te vermijden."
                reason_en = f"RH dropping low ({hum_f:.1f}% vs {target_hum:.0f}% target); finish FAE cycle to protect substrate moisture."
            else:
                expected_action = "FAE_ON"
                reason_nl = f"FAE-ventilatie ververst lucht ({fae_rate:.1f}%/min); verwachte RV na nevelperiode ~{predicted_15m:.1f}%."
                reason_en = f"FAE cycle refreshing air ({fae_rate:.1f}%/min); projected RH after settle ~{predicted_15m:.1f}%."
        else:
            predicted_15m = round(max(40.0, min(99.5, hum_f + (drift_hr * 0.25))), 1)
            if hum_f < target_hum - 3.0:
                expected_action = "HUMIDIFIER_ON"
                recommended_min = max(1, min(12, int(round(deficit / hum_rate))))
                reason_nl = f"RV {hum_f:.1f}% ligt {deficit:.1f}% onder doel ({target_hum:.0f}%); Co-Pilot voorspelt ~{recommended_min} min mist (+{hum_rate:.1f}%/min)."
                reason_en = f"RH {hum_f:.1f}% is {deficit:.1f}% below target ({target_hum:.0f}%); Co-Pilot recommends ~{recommended_min} min mist (+{hum_rate:.1f}%/min)."
            elif hum_f >= target_hum + 4.5 and not exhaust_locked:
                expected_action = "FAE_ON"
                reason_nl = f"RV {hum_f:.1f}% is hoog boven doel ({target_hum:.0f}%); korte FAE-puls verlaagt mist/CO₂."
                reason_en = f"RH {hum_f:.1f}% is well above target ({target_hum:.0f}%); brief FAE pulse restores fresh air."
            else:
                expected_action = "HOLD"
                reason_nl = f"Klimaat stabiel op {hum_f:.1f}% RV (doel {target_hum:.0f}%, 15m prognose {predicted_15m:.1f}%). Regelsysteem blijft in balans."
                reason_en = f"Climate balanced at {hum_f:.1f}% RH (target {target_hum:.0f}%, 15m forecast {predicted_15m:.1f}%). Rules in equilibrium."
    else:
        reason_nl = "Nog geen recente optische hygrometer-meting; Pi blijft veilig draaien op interval-regels en leert van elke schakelactie."
        reason_en = "No recent optical hygrometer sample; Pi runs safely on interval rules while logging switch telemetry."
        confidence = max(45, confidence - 20)

    prompt = (
        f"MycoLab Chamber State | RH={cur_hum if cur_hum is not None else 'N/A'}% (target {target_hum:.0f}%) "
        f"| T={cur_temp if cur_temp is not None else 'N/A'}C (target {target_temp:.1f}C) "
        f"| VPD={vpd_kpa if vpd_kpa is not None else 'N/A'}kPa "
        f"| Humidifier={'ON' if humidifier_on else 'OFF'} Fan={'ON' if fan_on else 'OFF'} Lock={lock_remaining_sec}s "
        f"| LearnedRates(mist={hum_rate:.2f}%/m, fae={fae_rate:.2f}%/m, drift={drift_hr:.2f}%/h) "
        f"| Expected={expected_action} RecMistMin={recommended_min}"
    )

    return {
        "timestamp": now_ts,
        "humidity_pct": round(float(cur_hum), 1) if isinstance(cur_hum, (int, float)) else None,
        "temp_c": round(float(cur_temp), 2) if isinstance(cur_temp, (int, float)) else None,
        "vpd_kpa": vpd_kpa,
        "target_humidity_pct": round(target_hum, 1),
        "target_temp_c": round(target_temp, 1),
        "sensor_age_sec": sensor_age_sec,
        "humidifier_on": humidifier_on,
        "fan_on": fan_on,
        "light_on": light_on,
        "exhaust_locked": exhaust_locked,
        "lock_remaining_sec": lock_remaining_sec,
        "expected_action": expected_action,
        "recommended_humidifier_duration_min": recommended_min,
        "predicted_humidity_15m_pct": predicted_15m,
        "confidence_pct": max(30, min(98, int(confidence))),
        "reason_nl": reason_nl,
        "reason_en": reason_en,
        "llm_context_prompt": prompt,
    }


def evaluate_rule_action(dev_type: str, is_on: bool, trigger: str):
    """Compares a real Pi Rule Engine switch action with the Co-Pilot forecast and logs agreement."""
    global _LAST_RULE_EVAL_TS, _LAST_RULE_ACTION_KEY
    if dev_type not in ("Humidifier", "ExhaustFan", "Fan"):
        return

    canon = "HUMIDIFIER" if dev_type == "Humidifier" else "FAE"
    actual_action = f"{canon}_{'ON' if is_on else 'OFF'}"
    now = time.time()

    with _LOCK:
        if actual_action == _LAST_RULE_ACTION_KEY and (now - _LAST_RULE_EVAL_TS) < 90.0:
            return
        _LAST_RULE_EVAL_TS = now
        _LAST_RULE_ACTION_KEY = actual_action

    forecast = compute_copilot_forecast()
    expected = forecast.get("expected_action", "HOLD")
    conf = int(forecast.get("confidence_pct") or 75)

    if expected == actual_action:
        agreement = min(99, max(90, conf + 8))
    elif expected == "HOLD":
        # Interval schedule triggered proactively while climate was in tolerance
        agreement = 84
    elif expected.startswith(canon):
        # Opposite direction on same device
        agreement = 55
    else:
        agreement = 72

    item = {
        "id": f"pi-eval-{int(now * 1000)}",
        "timestamp": now,
        "title": f"Co-Pilot Vergelijking: {canon} {'AAN' if is_on else 'UIT'}",
        "ai_prediction": f"{forecast.get('reason_nl')} (Verwachting: {expected})",
        "rule_engine_action": f"{trigger} → {actual_action}",
        "agreement_score_pct": agreement,
        "executed_by_node": "Raspberry Pi 3B Co-Pilot",
    }

    with _LOCK:
        _INSIGHTS.insert(0, item)
        if len(_INSIGHTS) > 40:
            _INSIGHTS[:] = _INSIGHTS[:40]
        _atomic_write(_insights_path(), _INSIGHTS)


def _refresh_online_flags(hub_ip: str = "192.168.50.115"):
    now = time.time()
    _NODES["pi3b-hub-coordinator"] = _pi_coordinator_node(hub_ip)
    stale_cutoff = 180.0  # 3 minutes
    drop_cutoff = 86400.0  # 24 hours
    to_drop = []
    for nid, node in _NODES.items():
        if nid == "pi3b-hub-coordinator":
            node["is_online"] = True
            node["last_seen"] = now
            continue
        last_seen = float(node.get("last_seen") or 0.0)
        age = now - last_seen
        if age > drop_cutoff:
            to_drop.append(nid)
        else:
            node["is_online"] = (age <= stale_cutoff)
    for nid in to_drop:
        _NODES.pop(nid, None)


def touch_kiosk_node(client_ip: str = ""):
    """Registers/refreshes the Galaxy S6 WallPanel Pro node whenever the kiosk UI is active."""
    with _LOCK:
        _NODES["galaxy-s6-wallpanel"] = {
            "id": "galaxy-s6-wallpanel",
            "device_name": "Galaxy S6 WallPanel Pro",
            "platform_type": "Android",
            "ip_address": client_ip or "Cleanroom LAN",
            "cpu_cores": 0,
            "ram_mb": 0,
            "has_neural_engine": False,
            "neural_engine_cores": 0,
            "is_charging": True,
            "is_online": True,
            "last_seen": time.time(),
            "assigned_role": "Cleanroom Kiosk & Live Scherm (Geen AI-belasting)",
            "is_coordinator": False,
            "is_compute_contributor": False,
            "is_dedicated_camera": False,
            "thermal_state": "nominal",
            "model_status": "Kiosk Viewer Only",
        }


def record_climate_sample(reading: Dict[str, Any]):
    """Resolves pending relay effect windows when a fresh sensor sample arrives."""
    now = time.time()
    hum = reading.get("humidity")
    temp = reading.get("temperature")
    if hum is None:
        return

    changed = False
    with _LOCK:
        for dev_type, pending in list(_PENDING_RELAY_EFFECTS.items()):
            started_ts = float(pending.get("ts") or 0.0)
            # Measure outcome 60s to 900s after relay start/stop
            if now - started_ts >= 60.0:
                exp_idx = pending.get("exp_index")
                if isinstance(exp_idx, int) and 0 <= exp_idx < len(_EXPERIENCES):
                    start_hum = _EXPERIENCES[exp_idx].get("humidity_pct")
                    start_temp = _EXPERIENCES[exp_idx].get("temp_c")
                    if isinstance(start_hum, (int, float)):
                        delta = round(float(hum) - float(start_hum), 2)
                        _EXPERIENCES[exp_idx]["humidity_delta_pct"] = delta
                        dur_sec = _EXPERIENCES[exp_idx].get("duration_sec")
                        eff_min = max(1.0, (float(dur_sec) if isinstance(dur_sec, (int, float)) and dur_sec > 0 else (now - started_ts)) / 60.0)
                        _EXPERIENCES[exp_idx]["rate_pct_per_min"] = round(delta / eff_min, 2)
                    if isinstance(start_temp, (int, float)) and isinstance(temp, (int, float)):
                        _EXPERIENCES[exp_idx]["temp_delta_c"] = round(float(temp) - float(start_temp), 2)
                    _EXPERIENCES[exp_idx]["outcome_ts"] = now
                    changed = True
                _PENDING_RELAY_EFFECTS.pop(dev_type, None)

        if changed:
            _atomic_write(_experiences_path(), _EXPERIENCES[-300:])


def record_relay_event(device_name: str, dev_type: str, is_on: bool, trigger: str):
    """Logs a real hardware relay event + runtime + climate baseline for Mesh AI learning."""
    latest = _CLIMATE_REF.get("latest_reading") or {}
    hum = latest.get("humidity")
    temp = latest.get("temperature")

    now = time.time()
    vpd_kpa = None
    if isinstance(temp, (int, float)) and isinstance(hum, (int, float)) and hum > 0:
        svp = 0.6108 * math.exp((17.27 * float(temp)) / (float(temp) + 237.3))
        vpd_kpa = round(max(0.0, svp * (1.0 - float(hum) / 100.0)), 3)

    duration_sec = None
    with _LOCK:
        if is_on:
            _ACTIVE_RUNS[dev_type] = now
        else:
            started = _ACTIVE_RUNS.pop(dev_type, None)
            if isinstance(started, (int, float)) and now >= started:
                duration_sec = round(now - started, 1)

    entry = {
        "timestamp": now,
        "time_str": datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
        "device_name": device_name,
        "device_type": dev_type,
        "action": "ON" if is_on else "OFF",
        "trigger": trigger,
        "duration_sec": duration_sec,
        "temp_c": round(float(temp), 2) if isinstance(temp, (int, float)) else None,
        "humidity_pct": round(float(hum), 1) if isinstance(hum, (int, float)) else None,
        "vpd_kpa": vpd_kpa,
        "humidity_delta_pct": None,
        "rate_pct_per_min": None,
        "temp_delta_c": None,
    }

    with _LOCK:
        _EXPERIENCES.append(entry)
        if len(_EXPERIENCES) > 300:
            _EXPERIENCES[:] = _EXPERIENCES[-300:]
        exp_index = len(_EXPERIENCES) - 1

        if dev_type in ("Humidifier", "ExhaustFan", "Fan") and isinstance(hum, (int, float)):
            _PENDING_RELAY_EFFECTS[dev_type] = {
                "ts": now,
                "exp_index": exp_index,
            }

        _atomic_write(_experiences_path(), _EXPERIENCES)


def register_mesh_routes(app, storage_dir: str, climate_state: Dict[str, Any], get_hub_ip_fn, hub_ctx: Optional[Dict[str, Any]] = None):
    global _STORAGE_DIR, _CLIMATE_REF, _HUB_CTX
    _STORAGE_DIR = storage_dir
    _CLIMATE_REF = climate_state
    _HUB_CTX = hub_ctx if isinstance(hub_ctx, dict) else {}
    _load_state()
    with _LOCK:
        _refresh_online_flags(get_hub_ip_fn())

    @app.middleware("http")
    async def mesh_kiosk_presence_middleware(request: Request, call_next):
        path = request.url.path or "/"
        if path in ("/kiosk", "/api/live_data") or path.startswith("/api/boost"):
            client_ip = request.client.host if request.client else ""
            touch_kiosk_node(client_ip)
        return await call_next(request)

    @app.post("/api/mesh/register")
    def mesh_register(request: Request, payload: Dict[str, Any] = Body(...)):
        nid = str(payload.get("id") or "").strip()
        if not nid:
            return JSONResponse(status_code=400, content={"success": False, "error": "Missing node id"})

        client_ip = str(payload.get("ip_address") or "").strip()
        if not client_ip or client_ip.lower().startswith("lokaal"):
            client_ip = request.client.host if request.client else "LAN"

        is_contrib = bool(payload.get("is_compute_contributor", False))
        is_cam = bool(payload.get("is_dedicated_camera", False))
        thermal = str(payload.get("thermal_state") or "nominal")
        model_status = str(payload.get("model_status") or ("Edge Co-Pilot Ready" if is_contrib else "Viewer"))

        node = {
            "id": nid,
            "device_name": str(payload.get("device_name") or "iPhone Node"),
            "platform_type": str(payload.get("platform_type") or "iPhone"),
            "ip_address": client_ip,
            "cpu_cores": int(payload.get("cpu_cores") or 0) if is_contrib else 0,
            "ram_mb": int(payload.get("ram_mb") or 0) if is_contrib else 0,
            "has_neural_engine": bool(payload.get("has_neural_engine", False)) and is_contrib,
            "neural_engine_cores": int(payload.get("neural_engine_cores") or 0) if is_contrib else 0,
            "is_charging": bool(payload.get("is_charging", False)),
            "is_online": True,
            "last_seen": time.time(),
            "assigned_role": str(payload.get("assigned_role") or (
                "Kweekcam + Edge AI Node (Vrije Rekenkracht)" if (is_cam and is_contrib)
                else ("Edge AI Rekennode" if is_contrib else "Controller / Viewer (Batterij Sparen)")
            )),
            "is_coordinator": False,
            "is_compute_contributor": is_contrib,
            "is_dedicated_camera": is_cam,
            "thermal_state": thermal,
            "model_status": model_status,
        }

        with _LOCK:
            _NODES[nid] = node
            _refresh_online_flags(get_hub_ip_fn())
            _atomic_write(_nodes_path(), _NODES)
            nodes_list = list(_NODES.values())
            insights_copy = list(_INSIGHTS[:20])

        stats = _compute_chamber_physics()
        return {
            "success": True,
            "node": node,
            "nodes": nodes_list,
            "stats": stats,
            "copilot_summary": _compute_copilot_summary(stats),
            "insights": insights_copy,
        }

    @app.get("/api/mesh/nodes")
    def mesh_get_nodes():
        with _LOCK:
            _refresh_online_flags(get_hub_ip_fn())
            nodes_list = sorted(
                _NODES.values(),
                key=lambda n: (0 if n.get("is_coordinator") else (1 if n.get("is_compute_contributor") else 2), str(n.get("device_name", "")))
            )
            insights_copy = list(_INSIGHTS[:20])

        online_contrib = [n for n in nodes_list if n.get("is_online") and n.get("is_compute_contributor")]
        stats = _compute_chamber_physics()
        return {
            "success": True,
            "server_time": time.time(),
            "nodes": nodes_list,
            "pooled": {
                "online_nodes": sum(1 for n in nodes_list if n.get("is_online")),
                "active_compute_nodes": len(online_contrib),
                "total_cpu_cores": sum(int(n.get("cpu_cores") or 0) for n in online_contrib),
                "total_neural_cores": sum(int(n.get("neural_engine_cores") or 0) for n in online_contrib),
                "total_ram_mb": sum(int(n.get("ram_mb") or 0) for n in online_contrib),
            },
            "stats": stats,
            "copilot_summary": _compute_copilot_summary(stats),
            "insights": insights_copy,
        }

    @app.get("/api/mesh/history")
    def mesh_get_history(limit: int = 100):
        clamped = max(1, min(300, int(limit)))
        with _LOCK:
            exps = list(_EXPERIENCES[-clamped:])
        return {
            "success": True,
            "stats": _compute_chamber_physics(),
            "experiences": list(reversed(exps)),
        }

    @app.get("/api/mesh/context")
    def mesh_get_context():
        stats = _compute_chamber_physics()
        snap = _safe_hub_snapshot()
        forecast = compute_copilot_forecast(_CLIMATE_REF, snap, stats)
        summary = _compute_copilot_summary(stats)
        with _LOCK:
            recent = list(reversed(_EXPERIENCES[-15:]))
        return {
            "success": True,
            "server_time": time.time(),
            "stats": stats,
            "forecast": forecast,
            "copilot_summary": summary,
            "recent_experiences": recent,
        }

    @app.get("/api/mesh/insights")
    def mesh_get_insights():
        stats = _compute_chamber_physics()
        with _LOCK:
            insights_copy = list(_INSIGHTS[:40])
        return {
            "success": True,
            "copilot_summary": _compute_copilot_summary(stats),
            "insights": insights_copy,
        }

    @app.post("/api/mesh/insights")
    def mesh_post_insight(payload: Dict[str, Any] = Body(...)):
        item = {
            "id": str(payload.get("id") or f"ins-{int(time.time() * 1000)}"),
            "timestamp": float(payload.get("timestamp") or time.time()),
            "title": str(payload.get("title") or "Co-Pilot Analyse"),
            "ai_prediction": str(payload.get("ai_prediction") or ""),
            "rule_engine_action": str(payload.get("rule_engine_action") or ""),
            "agreement_score_pct": max(0, min(100, int(payload.get("agreement_score_pct") or 90))),
            "executed_by_node": str(payload.get("executed_by_node") or "iPhone Edge AI"),
        }
        with _LOCK:
            _INSIGHTS.insert(0, item)
            if len(_INSIGHTS) > 40:
                _INSIGHTS[:] = _INSIGHTS[:40]
            _atomic_write(_insights_path(), _INSIGHTS)
            insights_copy = list(_INSIGHTS[:40])
        stats = _compute_chamber_physics()
        return {
            "success": True,
            "insight": item,
            "copilot_summary": _compute_copilot_summary(stats),
            "insights": insights_copy,
        }
