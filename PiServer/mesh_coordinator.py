#!/usr/bin/env python3
"""
MycoLab Distributed Mesh AI Coordinator (Raspberry Pi 3B Mainframe)
===================================================================
Ultra-lightweight (< 5 MB RAM) 24/7 coordinator running on the Raspberry Pi 3B:
- Tracks live nodes (Pi 3B, Dedicated Camera iPhone, Personal Monitor iPhone, Galaxy S6 WallPanel Kiosk)
- Respects each device's `is_compute_contributor` toggle & thermal state
- Logs real chamber relay + climate experiences (`mesh_experiences.json`) for future Custom LLM training
- Computes lightweight real-time tent physics metrics (humidifier gain, FAE drop, cycle counts)
- Receives & serves Co-Pilot AI predictions alongside the deterministic rule engine
"""

import os
import json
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

_STORAGE_DIR = os.path.dirname(os.path.abspath(__file__))
_CLIMATE_REF: Dict[str, Any] = {}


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
    fae_drops: List[float] = []
    temps: List[float] = []
    hums: List[float] = []

    for e in exps:
        if isinstance(e.get("temp_c"), (int, float)):
            temps.append(float(e["temp_c"]))
        if isinstance(e.get("humidity_pct"), (int, float)):
            hums.append(float(e["humidity_pct"]))
        delta = e.get("humidity_delta_pct")
        if isinstance(delta, (int, float)):
            dtype = str(e.get("device_type") or "")
            if dtype == "Humidifier" and delta > -5.0:
                hum_gains.append(float(delta))
            elif dtype in ("ExhaustFan", "Fan") and delta < 5.0:
                fae_drops.append(float(delta))

    return {
        "total_experiences": len(exps),
        "humidifier_samples": len(hum_gains),
        "avg_humidifier_delta_pct": round(sum(hum_gains) / len(hum_gains), 2) if hum_gains else None,
        "fae_samples": len(fae_drops),
        "avg_fae_delta_pct": round(sum(fae_drops) / len(fae_drops), 2) if fae_drops else None,
        "avg_temp_c": round(sum(temps) / len(temps), 2) if temps else None,
        "avg_humidity_pct": round(sum(hums) / len(hums), 1) if hums else None,
    }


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
            # Measure outcome 60s to 600s after relay turn-off / event
            if now - started_ts >= 60.0:
                exp_idx = pending.get("exp_index")
                if isinstance(exp_idx, int) and 0 <= exp_idx < len(_EXPERIENCES):
                    start_hum = _EXPERIENCES[exp_idx].get("humidity_pct")
                    start_temp = _EXPERIENCES[exp_idx].get("temp_c")
                    if isinstance(start_hum, (int, float)):
                        _EXPERIENCES[exp_idx]["humidity_delta_pct"] = round(float(hum) - float(start_hum), 2)
                    if isinstance(start_temp, (int, float)) and isinstance(temp, (int, float)):
                        _EXPERIENCES[exp_idx]["temp_delta_c"] = round(float(temp) - float(start_temp), 2)
                    _EXPERIENCES[exp_idx]["outcome_ts"] = now
                    changed = True
                _PENDING_RELAY_EFFECTS.pop(dev_type, None)

        if changed:
            _atomic_write(_experiences_path(), _EXPERIENCES[-300:])


def record_relay_event(device_name: str, dev_type: str, is_on: bool, trigger: str):
    """Logs a real hardware relay event + climate baseline for Mesh AI learning."""
    latest = _CLIMATE_REF.get("latest_reading") or {}
    hum = latest.get("humidity")
    temp = latest.get("temperature")

    now = time.time()
    vpd_kpa = None
    if isinstance(temp, (int, float)) and isinstance(hum, (int, float)) and hum > 0:
        import math
        svp = 0.6108 * math.exp((17.27 * float(temp)) / (float(temp) + 237.3))
        vpd_kpa = round(max(0.0, svp * (1.0 - float(hum) / 100.0)), 3)

    entry = {
        "timestamp": now,
        "time_str": datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
        "device_name": device_name,
        "device_type": dev_type,
        "action": "ON" if is_on else "OFF",
        "trigger": trigger,
        "temp_c": round(float(temp), 2) if isinstance(temp, (int, float)) else None,
        "humidity_pct": round(float(hum), 1) if isinstance(hum, (int, float)) else None,
        "vpd_kpa": vpd_kpa,
        "humidity_delta_pct": None,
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


def register_mesh_routes(app, storage_dir: str, climate_state: Dict[str, Any], get_hub_ip_fn):
    global _STORAGE_DIR, _CLIMATE_REF
    _STORAGE_DIR = storage_dir
    _CLIMATE_REF = climate_state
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
        }

        with _LOCK:
            _NODES[nid] = node
            _refresh_online_flags(get_hub_ip_fn())
            _atomic_write(_nodes_path(), _NODES)
            nodes_list = list(_NODES.values())

        return {
            "success": True,
            "node": node,
            "nodes": nodes_list,
            "stats": _compute_chamber_physics(),
            "insights": list(_INSIGHTS[:20]),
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
            "stats": _compute_chamber_physics(),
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

    @app.get("/api/mesh/insights")
    def mesh_get_insights():
        with _LOCK:
            return {"success": True, "insights": list(_INSIGHTS[:40])}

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
        return {"success": True, "insight": item}
