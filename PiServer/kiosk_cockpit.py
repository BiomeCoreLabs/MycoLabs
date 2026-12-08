#!/usr/bin/env python3
"""
MycoLab Cleanroom & Live Kweekcam Backend
=========================================
Serves the responsive 4-page swipeable Cleanroom UI for Galaxy S6 / WallPanel,
provides real sensor telemetry + live schedule/boost countdown timers,
LiveKit WebRTC room auto-discovery & viewer token signing, and persistent settings.
"""

import os
import json
import time
import math
import hmac
import hashlib
import base64
import shutil
import threading
import urllib.request
from datetime import datetime
from typing import Dict, Any, Optional
from fastapi import Body
from fastapi.responses import HTMLResponse, Response, FileResponse, JSONResponse

DIR = os.path.dirname(os.path.abspath(__file__))
STATIC_DIR = os.path.join(DIR, "static")

LIVEKIT_API_KEY = "mycolab_key"
LIVEKIT_API_SECRET = "mycolab_secret_lab_key_2026"
LIVEKIT_HTTP_URL = "http://127.0.0.1:7880"
APPLE_EPOCH_OFFSET = 978307200.0

DEFAULT_SETTINGS = {
    "sleep_timeout_sec": 120,
    "sleep_show_clock": True,
    "night_dim_mode": "auto",  # "off", "auto", "on"
    "night_start_hour": 21,
    "night_end_hour": 7,
    "brightness_pct": 100,
    "fae_boost_sec": 180,
    "mist_boost_sec": 60,
    "maintenance_minutes": 15,
    "alert_sound_enabled": False,
    "livekit_auto_connect": True,
    "livekit_quality": "medium",  # "low", "medium", "high"
    "cam_rotation": 0,            # 0, 90, 180, 270
    "cam_fit": "cover"            # "cover" or "contain"
}

ACTIVE_BOOSTS: Dict[str, Dict[str, Any]] = {}
_BOOST_LOCK = threading.Lock()

_HISTORY_LOCK = threading.Lock()
_NOTES_LOCK = threading.Lock()

DEFAULT_CHECKLIST = [
    {"id": "chk_water", "text": "💧 Watertank bevochtiger controleren", "done": False},
    {"id": "chk_tent", "text": "👀 Bakken op groei & contaminatie checken", "done": False},
    {"id": "chk_filter", "text": "🌬️ FAE / HEPA filter & ventilator checken", "done": False},
    {"id": "chk_clean", "text": "🧴 Werkvlak & Cleanroom 70% alcohol", "done": False},
    {"id": "chk_cam", "text": "📱 Camera-iPhone op lader & scherp beeld", "done": False},
]


def _history_path(hub_ctx: Dict[str, Any]) -> str:
    storage_dir = hub_ctx.get("storage_dir") or DIR
    return os.path.join(storage_dir, "climate_history.json")


def _notes_path(hub_ctx: Dict[str, Any]) -> str:
    storage_dir = hub_ctx.get("storage_dir") or DIR
    return os.path.join(storage_dir, "cleanroom_notes.json")


def _load_history(hub_ctx: Dict[str, Any]):
    p = _history_path(hub_ctx)
    if os.path.exists(p):
        try:
            with open(p, "r", encoding="utf-8") as f:
                arr = json.load(f)
            if isinstance(arr, list):
                cutoff = time.time() - 86400
                return [pt for pt in arr if isinstance(pt, dict) and float(pt.get("ts", 0)) >= cutoff]
        except Exception:
            pass
    return []


def _record_history_point(hub_ctx: Dict[str, Any], climate: Dict[str, Any]):
    if not climate:
        return
    t = climate.get("temp")
    h = climate.get("hum")
    v = climate.get("vpd")
    c = climate.get("co2")
    if t is None and h is None:
        return
    now_ts = int(time.time())
    with _HISTORY_LOCK:
        arr = _load_history(hub_ctx)
        if arr and (now_ts - int(arr[-1].get("ts", 0))) < 55:
            return
        arr.append({
            "ts": now_ts,
            "temp": round(float(t), 1) if t is not None else None,
            "hum": round(float(h), 1) if h is not None else None,
            "vpd": round(float(v), 2) if v is not None else None,
            "co2": int(round(float(c))) if c is not None else None,
        })
        cutoff = now_ts - 86400
        arr = [pt for pt in arr if int(pt.get("ts", 0)) >= cutoff][-1440:]
        p = _history_path(hub_ctx)
        try:
            os.makedirs(os.path.dirname(p), exist_ok=True)
            tmp = p + ".tmp"
            with open(tmp, "w", encoding="utf-8") as f:
                json.dump(arr, f, separators=(",", ":"))
            os.replace(tmp, p)
        except Exception:
            pass


def _load_lab_notes(hub_ctx: Dict[str, Any]) -> Dict[str, Any]:
    p = _notes_path(hub_ctx)
    with _NOTES_LOCK:
        if os.path.exists(p):
            try:
                with open(p, "r", encoding="utf-8") as f:
                    d = json.load(f)
                if isinstance(d, dict):
                    d.setdefault("checklist", [dict(x) for x in DEFAULT_CHECKLIST])
                    d.setdefault("notes", [])
                    return d
            except Exception:
                pass
        return {"checklist": [dict(x) for x in DEFAULT_CHECKLIST], "notes": []}


def _save_lab_notes(hub_ctx: Dict[str, Any], data: Dict[str, Any]):
    p = _notes_path(hub_ctx)
    with _NOTES_LOCK:
        try:
            os.makedirs(os.path.dirname(p), exist_ok=True)
            tmp = p + ".tmp"
            with open(tmp, "w", encoding="utf-8") as f:
                json.dump(data, f, indent=2)
            os.replace(tmp, p)
        except Exception as e:
            print(f"⚠️ [Pi LabNotes] Opslaan mislukt: {e}")



def _b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def sign_livekit_jwt(video_claims: Dict[str, Any], identity: str, name: Optional[str] = None, ttl_sec: int = 43200) -> str:
    now = int(time.time())
    header = {"alg": "HS256", "typ": "JWT"}
    payload: Dict[str, Any] = {
        "exp": now + ttl_sec,
        "nbf": now - 60,
        "iss": LIVEKIT_API_KEY,
        "sub": identity,
        "video": video_claims
    }
    if name:
        payload["name"] = name
    h_b64 = _b64url(json.dumps(header, separators=(",", ":")).encode("utf-8"))
    p_b64 = _b64url(json.dumps(payload, separators=(",", ":")).encode("utf-8"))
    signing_input = f"{h_b64}.{p_b64}"
    sig = hmac.new(LIVEKIT_API_SECRET.encode("utf-8"), signing_input.encode("utf-8"), hashlib.sha256).digest()
    return f"{signing_input}.{_b64url(sig)}"


def discover_livekit_room(preferred_room: Optional[str] = None) -> Dict[str, Any]:
    """Queries local LiveKit RoomService for active publisher rooms and returns a viewer token."""
    try:
        admin_tok = sign_livekit_jwt({"roomList": True}, identity="pi-kiosk-discovery", ttl_sec=120)
        req = urllib.request.Request(
            f"{LIVEKIT_HTTP_URL}/twirp/livekit.RoomService/ListRooms",
            data=b"{}",
            headers={"Authorization": f"Bearer {admin_tok}", "Content-Type": "application/json"}
        )
        with urllib.request.urlopen(req, timeout=1.5) as resp:
            data = json.loads(resp.read().decode("utf-8"))
        rooms = data.get("rooms", [])
        active_rooms = [r for r in rooms if int(r.get("num_publishers", 0)) > 0]
        # Prefer mycolab-cam- rooms first
        active_rooms.sort(key=lambda r: (0 if str(r.get("name", "")).startswith("mycolab-cam-") else 1, -int(r.get("num_publishers", 0))))
        room_names = [str(r.get("name")) for r in active_rooms if r.get("name")]
        if not active_rooms:
            return {"online": True, "active": False, "room_name": None, "rooms": [], "token": None, "ws_port": 7880, "num_publishers": 0}

        chosen = active_rooms[0]
        if preferred_room:
            for r in active_rooms:
                if str(r.get("name")) == preferred_room:
                    chosen = r
                    break
        room_name = chosen.get("name")
        viewer_tok = sign_livekit_jwt(
            {"room": room_name, "roomJoin": True, "canSubscribe": True, "canPublish": False, "canPublishData": True},
            identity=f"wallpanel-kiosk-{int(time.time()) % 100000}",
            name="Cleanroom Scherm"
        )
        return {
            "online": True,
            "active": True,
            "room_name": room_name,
            "rooms": room_names,
            "token": viewer_tok,
            "ws_port": 7880,
            "num_publishers": int(chosen.get("num_publishers", 0))
        }
    except Exception as e:
        return {"online": False, "active": False, "room_name": None, "rooms": [], "token": None, "ws_port": 7880, "error": str(e)}


def calculate_vpd(temp_c, hum_pct):
    if temp_c is None or hum_pct is None:
        return None
    try:
        vp_sat = 0.61078 * math.exp((17.27 * temp_c) / (temp_c + 237.3))
        vpd = vp_sat * (1.0 - (hum_pct / 100.0))
        return max(0.0, round(vpd, 2))
    except Exception:
        return None


def _to_unix_ts(val) -> Optional[float]:
    if val is None:
        return None
    if isinstance(val, (int, float)):
        v = float(val)
        if v <= 0:
            return None
        return v + APPLE_EPOCH_OFFSET if v < 1000000000.0 else v
    if isinstance(val, str) and val.strip():
        try:
            s = val.strip().replace("Z", "+00:00")
            return datetime.fromisoformat(s).timestamp()
        except Exception:
            try:
                v = float(val)
                return v + APPLE_EPOCH_OFFSET if v < 1000000000.0 else v
            except Exception:
                return None
    return None


def _format_age(ts: Optional[float], prefix: str = "") -> str:
    if not ts:
        return "Wachten op sync"
    age = max(0, int(time.time() - ts))
    if age < 60:
        s = f"{age}s geleden"
    elif age < 3600:
        s = f"{age // 60}m geleden"
    else:
        s = f"{age // 3600}u geleden"
    return f"{prefix}{s}" if prefix else s


def _settings_path(hub_ctx: Dict[str, Any]) -> str:
    storage_dir = hub_ctx.get("storage_dir") or DIR
    return os.path.join(storage_dir, "kiosk_settings.json")


def load_kiosk_settings(hub_ctx: Dict[str, Any]) -> Dict[str, Any]:
    path = _settings_path(hub_ctx)
    cfg = dict(DEFAULT_SETTINGS)
    if os.path.exists(path):
        try:
            with open(path, "r", encoding="utf-8") as f:
                stored = json.load(f)
            if isinstance(stored, dict):
                cfg.update(stored)
        except Exception:
            pass
    return cfg


def save_kiosk_settings(hub_ctx: Dict[str, Any], updates: Dict[str, Any]) -> Dict[str, Any]:
    cfg = load_kiosk_settings(hub_ctx)
    for k, v in updates.items():
        if k in DEFAULT_SETTINGS:
            cfg[k] = v
    path = _settings_path(hub_ctx)
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            json.dump(cfg, f, indent=2)
    except Exception as e:
        print(f"⚠️ [Pi Kiosk] Kon settings niet opslaan: {e}")
    return cfg


def get_live_data_dict(devices, climate_state, load_database, hub_ctx: Dict[str, Any]) -> Dict[str, Any]:
    now_ts = time.time()
    db = load_database() or {}
    env_cfg = db.get("environmentConfig", {})

    # 1. Real Climate Readings (CLIMATE_STATE priority -> database.json real sensor -> manual)
    reading = climate_state.get("latest_reading")
    temp = None
    hum = None
    co2 = None
    temp_ts = None
    hum_ts = None
    temp_src = ""
    hum_src = ""

    s_ts = _to_unix_ts(env_cfg.get("latestSensorReadingTime"))
    m_ts = _to_unix_ts(env_cfg.get("manualReadingTime"))
    s_temp = env_cfg.get("latestSensorTempC")
    s_hum = env_cfg.get("latestSensorHumidityPct")
    m_temp = env_cfg.get("manualTempC")
    m_hum = env_cfg.get("manualHumidityPct")
    co2 = env_cfg.get("latestSensorCo2Ppm")

    # Effective DB values matching MycoModels.swift
    if m_ts and m_temp is not None and (not s_ts or s_temp is None or m_ts >= s_ts):
        temp, temp_ts, temp_src = m_temp, m_ts, "Handmatig • "
    elif s_temp is not None:
        temp, temp_ts, temp_src = s_temp, s_ts, ""

    if m_ts and m_hum is not None and (not s_ts or s_hum is None or m_ts >= s_ts):
        hum, hum_ts, hum_src = m_hum, m_ts, "Handmatig • "
    elif s_hum is not None:
        hum, hum_ts, hum_src = s_hum, s_ts, ""

    # Override if live /climate/reading in memory is newer
    if isinstance(reading, dict):
        r_ts = _to_unix_ts(reading.get("timestamp"))
        if reading.get("temperature") is not None and (not temp_ts or (r_ts and r_ts >= temp_ts)):
            temp, temp_ts, temp_src = reading.get("temperature"), r_ts, ""
        if reading.get("humidity") is not None and (not hum_ts or (r_ts and r_ts >= hum_ts)):
            hum, hum_ts, hum_src = reading.get("humidity"), r_ts, ""
        if reading.get("co2") is not None:
            co2 = reading.get("co2")

    target_temp = env_cfg.get("targetDayTempC", 23.5)
    target_hum = env_cfg.get("targetHumidityPct", 90)
    min_hum_alert = env_cfg.get("minHumidityAlertThresholdPct", 80)
    max_temp_alert = env_cfg.get("maxTempAlertThresholdC", 27.5)
    min_temp_alert = env_cfg.get("minTempAlertThresholdC", 18.0)
    max_co2_alert = env_cfg.get("maxCo2ThresholdPpm", 1000)

    real_vpd = calculate_vpd(temp, hum)

    # 2. Schedules + Boost Timers + Interlocks
    load_sched_fn = hub_ctx.get("load_schedules")
    sched_data = load_sched_fn() if callable(load_sched_fn) else {"autopilot_enabled": True, "schedules": []}
    sched_list = sched_data.get("schedules", [])
    exhaust_lock_until = float(climate_state.get("exhaust_lockout_until") or 0)
    lock_rem_sec = max(0, int(exhaust_lock_until - now_ts))

    def _canon_type(t: Optional[str]) -> str:
        c = (t or "").strip().lower()
        if c in ("exhaustfan", "fan"):
            return "ExhaustFan"
        if c in ("light", "growlight"):
            return "Light"
        if c == "humidifier":
            return "Humidifier"
        return (t or "").strip()

    def _find_sched(dev_id: str, dev_name: str, dev_type: str):
        c_type = _canon_type(dev_type)
        for s in sched_list:
            if (s.get("device_id") and str(s["device_id"]).lower() == dev_id.lower()) or \
               (s.get("name") and str(s["name"]).lower() == dev_name.lower()) or \
               (_canon_type(s.get("type")) == c_type and c_type != ""):
                return s
        return None

    autopilot_enabled = bool(sched_data.get("autopilot_enabled", True))
    maintenance_mode = bool(sched_data.get("maintenance_mode", False))
    m_until_ts = float(sched_data.get("maintenance_until") or 0)
    maintenance_remaining_sec = max(0, int(m_until_ts - now_ts)) if (maintenance_mode and m_until_ts > now_ts) else 0

    dev_list = []
    with _BOOST_LOCK:
        active_boosts_snapshot = dict(ACTIVE_BOOSTS)

    for dev_id, d in devices.items():
        d_type = d.get("type", "")
        c_type = _canon_type(d_type)
        d_name = d.get("name", "Apparaat")
        is_on = bool(d.get("is_on", False))
        remaining_on_sec = None
        next_cycle_sec = None
        is_boosting = False
        starting_soon = False
        effective_from_sec = 0

        sched = _find_sched(dev_id, d_name, d_type)
        auto_control_enabled = bool(sched.get("auto_control_enabled", True)) if sched else True
        autopilot_mode = str(sched.get("autopilot_mode") or "customInterval") if sched else "customInterval"
        eff_ts = _to_unix_ts(sched.get("schedule_effective_from")) if sched else None
        if eff_ts and eff_ts > now_ts:
            effective_from_sec = max(0, int(eff_ts - now_ts))

        boost_info = active_boosts_snapshot.get(dev_id)
        if boost_info and is_on and boost_info.get("until", 0) > now_ts:
            remaining_on_sec = max(0, int(boost_info["until"] - now_ts))
            is_boosting = True
        elif sched and autopilot_enabled and not maintenance_mode and auto_control_enabled and c_type in ["ExhaustFan", "Humidifier"]:
            interval_sec = max(60, int(sched.get("interval_minutes", 180)) * 60)
            duration_sec = max(60, int(sched.get("duration_minutes", 5)) * 60)
            start_ts = _to_unix_ts(sched.get("cycle_start_time"))
            if start_ts:
                elapsed = (now_ts - start_ts) % interval_sec
                if is_on and elapsed < duration_sec:
                    remaining_on_sec = max(0, int(duration_sec - elapsed))
                elif not is_on and effective_from_sec == 0:
                    if c_type == "Humidifier" and autopilot_mode == "auto":
                        # Sensor-driven auto mode: do not show fake fixed interval timer
                        next_cycle_sec = None
                    elif elapsed < duration_sec:
                        starting_soon = True
                    else:
                        next_cycle_sec = max(0, int(interval_sec - elapsed))

        dev_list.append({
            "id": dev_id,
            "name": d_name,
            "type": d_type,
            "is_on": is_on,
            "is_boosting": is_boosting,
            "auto_control_enabled": auto_control_enabled,
            "autopilot_mode": autopilot_mode,
            "effective_from_sec": effective_from_sec,
            "starting_soon": starting_soon,
            "remaining_on_sec": remaining_on_sec,
            "next_cycle_sec": next_cycle_sec,
            "lock_remaining_sec": lock_rem_sec if c_type == "ExhaustFan" else 0
        })

    # 3. Batches with Rich Metadata & Days-Active Counter
    raw_projects = db.get("projects", [])
    batches = []
    for p in raw_projects:
        if p.get("isArchived"):
            continue
        start_unix = _to_unix_ts(p.get("startDate"))
        days_active = max(0, int((now_ts - start_unix) // 86400)) if start_unix else None
        start_date_str = datetime.fromtimestamp(start_unix).strftime("%d-%m-%Y") if start_unix else ""
        mod_unix = _to_unix_ts(p.get("lastModifiedAt"))
        mod_age_str = _format_age(mod_unix) if mod_unix else ""
        batches.append({
            "id": p.get("id", ""),
            "strainName": p.get("strainName", p.get("strain", "Onbekend")),
            "batchNumber": p.get("batchNumber", 1),
            "skuCode": p.get("skuCode", ""),
            "qrCodeID": p.get("qrCodeID", ""),
            "phase": p.get("phase", p.get("currentStage", "Actief")),
            "shelfLocation": p.get("shelfLocation", ""),
            "containerName": p.get("containerName", "") or "Standaard Bak",
            "substrateName": p.get("substrateName", "") or p.get("recipeName", "") or "Nog geen substraat",
            "recipeName": p.get("recipeName", ""),
            "parentCultureLabel": p.get("parentCultureLabel", ""),
            "spawnToBulkRatio": p.get("spawnToBulkRatio", ""),
            "drySubstrateWeightGrams": p.get("drySubstrateWeightGrams", 0),
            "sterilizationNotes": p.get("sterilizationNotes", ""),
            "tags": p.get("tags", []),
            "startDateStr": start_date_str,
            "lastModifiedAge": mod_age_str,
            "daysActive": days_active,
            "colonizationPercent": p.get("colonizationPercent", 0.0)
        })

    # 4. Logs & System Health
    load_logs_fn = hub_ctx.get("load_logs")
    logs = load_logs_fn()[:15] if callable(load_logs_fn) else []

    usb_path = hub_ctx.get("usb_path", "/mnt/pi-storage")
    storage_free_gb = None
    storage_used_pct = None
    if os.path.exists(usb_path) and os.path.ismount(usb_path):
        try:
            tot, used, free = shutil.disk_usage(usb_path)
            storage_free_gb = round(free / (1024**3), 1)
            storage_used_pct = round((used / tot) * 100, 1)
        except Exception:
            pass

    cam_batt = env_cfg.get("cameraBatteryLevel")
    cam_batt_pct = int(round(float(cam_batt) * 100)) if cam_batt is not None else None

    check_lk = hub_ctx.get("check_livekit_online")
    lk_online = check_lk() if callable(check_lk) else False

    # Physical optical camera scan tracking
    opt_scan = None
    if isinstance(reading, dict) and reading.get("timestamp"):
        opt_scan = reading
    else:
        try:
            sp = os.path.join(hub_ctx.get("storage_dir") or DIR, "last_optical_scan.json")
            if os.path.exists(sp):
                with open(sp, "r", encoding="utf-8") as f:
                    opt_scan = json.load(f)
        except Exception:
            opt_scan = None

    opt_ts = _to_unix_ts(opt_scan.get("timestamp")) if isinstance(opt_scan, dict) else None
    if s_ts and (not opt_ts or s_ts > opt_ts):
        opt_ts = s_ts
        opt_source = "Optische Sensor (App)"
        opt_temp = s_temp
        opt_hum = s_hum
    elif opt_ts and isinstance(opt_scan, dict):
        opt_source = opt_scan.get("source") or "Optische Camera-Scan"
        opt_temp = opt_scan.get("temperature")
        opt_hum = opt_scan.get("humidity")
    else:
        opt_source = "Nog geen camera-scan"
        opt_temp = None
        opt_hum = None

    opt_time_str = datetime.fromtimestamp(opt_ts).strftime("%H:%M") if opt_ts else "--:--"
    opt_date_str = datetime.fromtimestamp(opt_ts).strftime("%d-%m %H:%M") if opt_ts else "Nog geen scan"
    opt_age_str = _format_age(opt_ts) if opt_ts else "Wacht op 1e scan"

    latest_sensor_ts = max([t for t in [temp_ts, hum_ts, opt_ts] if t], default=None)
    sensor_age_sec = max(0, int(now_ts - latest_sensor_ts)) if latest_sensor_ts else None
    sensor_stale = (sensor_age_sec is None) or (sensor_age_sec > 300)
    cam_charging = bool(env_cfg.get("cameraIsCharging", False))
    cam_batt_low = (cam_batt_pct is not None and cam_batt_pct <= 20 and not cam_charging)
    cam_unplugged = (cam_batt_pct is not None and not cam_charging)

    try:
        from kiosk_auth import get_last_nfc_scan
        last_nfc_scan = get_last_nfc_scan()
    except Exception:
        last_nfc_scan = None

    return {
        "last_nfc_scan": last_nfc_scan,
        "climate": {
            "has_temp": temp is not None,
            "has_hum": hum is not None,
            "temp": round(float(temp), 1) if temp is not None else None,
            "hum": round(float(hum), 1) if hum is not None else None,
            "co2": co2,
            "vpd": real_vpd,
            "target_temp": target_temp,
            "target_hum": target_hum,
            "min_hum_alert": min_hum_alert,
            "max_temp_alert": max_temp_alert,
            "min_temp_alert": min_temp_alert,
            "max_co2_alert": max_co2_alert,
            "temp_age": _format_age(temp_ts, temp_src),
            "hum_age": _format_age(hum_ts, hum_src),
            "last_scan_time": opt_time_str,
            "last_scan_date": opt_date_str,
            "last_scan_age": opt_age_str,
            "last_scan_source": opt_source,
            "last_scan_temp": round(float(opt_temp), 1) if opt_temp is not None else None,
            "last_scan_hum": round(float(opt_hum), 1) if opt_hum is not None else None
        },
        "autopilot_enabled": autopilot_enabled,
        "maintenance_mode": maintenance_mode,
        "maintenance_remaining_sec": maintenance_remaining_sec,
        "sensor_age_sec": sensor_age_sec,
        "sensor_stale": sensor_stale,
        "camera_batt_low": cam_batt_low,
        "camera_unplugged": cam_unplugged,
        "exhaust_lock_remaining_sec": lock_rem_sec,
        "devices": dev_list,
        "batches": batches,
        "batch_count": len(batches),
        "logs": logs,
        "last_log": env_cfg.get("lastAutopilotLogMessage", "24/7 Autopilot actief op Pi"),
        "camera_battery_pct": cam_batt_pct,
        "camera_is_charging": bool(env_cfg.get("cameraIsCharging", False)),
        "livekit_online": lk_online,
        "storage_free_gb": storage_free_gb,
        "storage_used_pct": storage_used_pct,
        "timestamp": datetime.now().strftime("%H:%M:%S")
    }


def generate_kiosk_camera_svg(climate_state):
    now_str = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    reading = climate_state.get("latest_reading")
    temp_str = f"{reading['temperature']:.1f}°C" if reading and reading.get("temperature") is not None else "--.-°C"
    hum_str = f"{reading['humidity']:.1f}%" if reading and reading.get("humidity") is not None else "--.-%"
    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 640 360" width="100%" height="100%" style="background:#05070a; font-family:-apple-system, sans-serif;">
        <rect width="640" height="360" fill="#070a10"/>
        <circle cx="320" cy="160" r="36" fill="none" stroke="rgba(88,166,255,0.28)" stroke-width="2" stroke-dasharray="4,4"/>
        <text x="320" y="166" text-anchor="middle" fill="#58A6FF" font-size="14" font-weight="700">CAM</text>
        <text x="320" y="218" text-anchor="middle" fill="#8B949E" font-size="13" font-weight="600">Wachten op LiveKit Kweekcamera...</text>
        <text x="320" y="242" text-anchor="middle" fill="#475569" font-size="11">{now_str} • {temp_str} • {hum_str}</text>
    </svg>"""


def register_kiosk_routes(app, devices, climate_state, load_database, hub_ctx: Optional[Dict[str, Any]] = None):
    """Registers Cleanroom Kiosk HTML, static LiveKit JS, settings, boost, and live data routes."""
    ctx = hub_ctx or {}

    # Background boost timer watchdog
    def _boost_watchdog():
        while True:
            time.sleep(2)
            now_ts = time.time()
            expired = []
            with _BOOST_LOCK:
                for d_id, info in list(ACTIVE_BOOSTS.items()):
                    dev = devices.get(d_id)
                    if not dev or not dev.get("is_on"):
                        ACTIVE_BOOSTS.pop(d_id, None)
                    elif now_ts >= info["until"]:
                        expired.append((d_id, info))
                        ACTIVE_BOOSTS.pop(d_id, None)
            sw_fn = ctx.get("switch_internal")
            for d_id, info in expired:
                if callable(sw_fn):
                    try:
                        sw_fn(d_id, False, trigger="Cleanroom Boost Voltooid", dev_type=info.get("type"))
                        # Sync schedule cycle_start_time so autopilot does not restart it immediately
                        ls_fn = ctx.get("load_schedules")
                        ss_fn = ctx.get("save_schedules")
                        if callable(ls_fn) and callable(ss_fn):
                            sd = ls_fn()
                            for s in sd.get("schedules", []):
                                if s.get("type") == info.get("type") or (s.get("name", "").lower() == info.get("name", "").lower()):
                                    dur = max(1, int(s.get("duration_minutes", 5))) * 60
                                    s["cycle_start_time"] = now_ts - dur
                            ss_fn(sd)
                    except Exception as e:
                        print(f"⚠️ [Pi Boost] Fout bij stoppen boost: {e}")

    threading.Thread(target=_boost_watchdog, daemon=True).start()

    def _climate_history_sampler():
        time.sleep(3)
        while True:
            try:
                live = get_live_data_dict(devices, climate_state, load_database, ctx)
                _record_history_point(ctx, live.get("climate", {}))
            except Exception:
                pass
            time.sleep(60)

    threading.Thread(target=_climate_history_sampler, daemon=True).start()

    @app.get("/", response_class=HTMLResponse)
    @app.get("/kiosk", response_class=HTMLResponse)
    def cleanroom_kiosk_route():
        html_path = os.path.join(STATIC_DIR, "cleanroom.html")
        if os.path.exists(html_path):
            with open(html_path, "r", encoding="utf-8") as f:
                return HTMLResponse(content=f.read())
        return HTMLResponse(content="<h1>cleanroom.html niet gevonden in PiServer/static/</h1>", status_code=404)

    @app.get("/static/{filename}")
    def serve_static_asset(filename: str):
        safe_name = os.path.basename(filename)
        fpath = os.path.join(STATIC_DIR, safe_name)
        if not os.path.exists(fpath):
            return JSONResponse(status_code=404, content={"error": "Not found"})
        media = "application/javascript" if safe_name.endswith(".js") else ("text/css" if safe_name.endswith(".css") else "text/html")
        return FileResponse(path=fpath, media_type=media)

    @app.get("/api/live_data")
    def api_live_data():
        return JSONResponse(content=get_live_data_dict(devices, climate_state, load_database, ctx))

    @app.get("/api/kiosk_settings")
    def api_get_kiosk_settings():
        return JSONResponse(content=load_kiosk_settings(ctx))

    @app.post("/api/kiosk_settings")
    def api_save_kiosk_settings(payload: Dict[str, Any] = Body(...)):
        cfg = save_kiosk_settings(ctx, payload)
        return JSONResponse(content={"success": True, "settings": cfg})

    @app.get("/api/livekit_room")
    def api_livekit_room(room: Optional[str] = None):
        return JSONResponse(content=discover_livekit_room(preferred_room=room))

    @app.post("/api/boost")
    def api_trigger_boost(payload: Dict[str, Any] = Body(...)):
        dev_type = payload.get("device_type", "")
        duration_sec = max(10, min(1800, int(payload.get("duration_sec", 60))))
        cancel = bool(payload.get("cancel", False))

        target_dev = None
        for d_id, d in devices.items():
            if d.get("type") == dev_type or (dev_type == "ExhaustFan" and d.get("type") == "Fan"):
                target_dev = d
                break
        if not target_dev:
            return JSONResponse(status_code=404, content={"success": False, "error": f"Geen apparaat gevonden voor {dev_type}"})

        sw_fn = ctx.get("switch_internal")
        if not callable(sw_fn):
            return JSONResponse(status_code=500, content={"success": False, "error": "Switch engine niet gekoppeld"})

        dev_id = target_dev["id"]
        if cancel:
            with _BOOST_LOCK:
                ACTIVE_BOOSTS.pop(dev_id, None)
            res = sw_fn(dev_id, False, trigger="WallPanel Cleanroom Stop", dev_type=target_dev.get("type"))
            ls_fn = ctx.get("load_schedules")
            ss_fn = ctx.get("save_schedules")
            if callable(ls_fn) and callable(ss_fn):
                sd = ls_fn()
                now_c = time.time()
                for s in sd.get("schedules", []):
                    if s.get("type") == target_dev.get("type") or (s.get("name", "").lower() == target_dev["name"].lower()):
                        dur = max(1, int(s.get("duration_minutes", 5))) * 60
                        s["cycle_start_time"] = now_c - dur
                ss_fn(sd)
            return JSONResponse(content={"success": bool(res.get("success")), "cancelled": True, "device": target_dev["name"]})

        res = sw_fn(dev_id, True, trigger="WallPanel Cleanroom Boost (Handmatig)", dev_type=target_dev.get("type"))
        if not res.get("success"):
            return JSONResponse(status_code=500, content={"success": False, "error": res.get("error", "Boost mislukt")})

        with _BOOST_LOCK:
            ACTIVE_BOOSTS[dev_id] = {
                "until": time.time() + duration_sec,
                "duration": duration_sec,
                "type": target_dev.get("type"),
                "name": target_dev["name"]
            }
        return JSONResponse(content={
            "success": True,
            "device": target_dev["name"],
            "device_id": dev_id,
            "duration_sec": duration_sec
        })

    @app.get("/camera/snapshot")
    def camera_snapshot_route():
        snapshot_path = "/tmp/latest_camera_snapshot.jpg"
        if os.path.exists(snapshot_path):
            return FileResponse(path=snapshot_path, media_type="image/jpeg", filename="snapshot.jpg")
        svg_content = generate_kiosk_camera_svg(climate_state).encode("utf-8")
        return Response(content=svg_content, media_type="image/svg+xml")

    @app.get("/api/climate_history")
    def api_climate_history(hours: int = 24):
        hours = max(1, min(24, int(hours)))
        try:
            live = get_live_data_dict(devices, climate_state, load_database, ctx)
            _record_history_point(ctx, live.get("climate", {}))
        except Exception:
            pass
        cutoff = time.time() - (hours * 3600)
        pts = [pt for pt in _load_history(ctx) if float(pt.get("ts", 0)) >= cutoff]
        temps = [pt["temp"] for pt in pts if pt.get("temp") is not None]
        hums = [pt["hum"] for pt in pts if pt.get("hum") is not None]
        vpds = [pt["vpd"] for pt in pts if pt.get("vpd") is not None]
        co2s = [pt["co2"] for pt in pts if pt.get("co2") is not None]
        stats = {
            "temp_min": min(temps) if temps else None,
            "temp_max": max(temps) if temps else None,
            "temp_avg": round(sum(temps) / len(temps), 1) if temps else None,
            "hum_min": min(hums) if hums else None,
            "hum_max": max(hums) if hums else None,
            "hum_avg": round(sum(hums) / len(hums), 1) if hums else None,
            "vpd_avg": round(sum(vpds) / len(vpds), 2) if vpds else None,
            "co2_max": max(co2s) if co2s else None,
        }
        return JSONResponse(content={"hours": hours, "count": len(pts), "points": pts, "stats": stats})

    @app.post("/api/maintenance")
    def api_maintenance_mode(payload: Dict[str, Any] = Body(...)):
        active = bool(payload.get("active", True))
        minutes = max(1, min(240, int(payload.get("minutes", 15))))
        ls_fn = ctx.get("load_schedules")
        ss_fn = ctx.get("save_schedules")
        sw_fn = ctx.get("switch_internal")
        if not callable(ls_fn) or not callable(ss_fn):
            return JSONResponse(status_code=500, content={"success": False, "error": "Schedules niet gekoppeld"})
        sd = ls_fn()
        sd["maintenance_mode"] = active
        sd["maintenance_until"] = (time.time() + minutes * 60) if active else 0
        ss_fn(sd)
        if active and callable(sw_fn):
            for d_id, dev in devices.items():
                if dev.get("is_on") and dev.get("type") in ("Humidifier", "ExhaustFan", "Fan"):
                    try:
                        sw_fn(d_id, False, trigger="WallPanel Onderhoudspauze", dev_type=dev.get("type"))
                    except Exception:
                        pass
            with _BOOST_LOCK:
                ACTIVE_BOOSTS.clear()
        return JSONResponse(content={
            "success": True,
            "maintenance_mode": active,
            "minutes": minutes if active else 0,
            "maintenance_remaining_sec": (minutes * 60) if active else 0
        })

    @app.get("/api/lab_notes")
    def api_get_lab_notes():
        return JSONResponse(content=_load_lab_notes(ctx))

    @app.post("/api/lab_notes")
    def api_post_lab_notes(payload: Dict[str, Any] = Body(...)):
        action = str(payload.get("action") or "").strip()
        data = _load_lab_notes(ctx)
        now_str = datetime.now().strftime("%d-%m %H:%M")

        if action == "toggle_check":
            cid = str(payload.get("id") or "")
            for item in data.get("checklist", []):
                if item.get("id") == cid:
                    item["done"] = not bool(item.get("done", False))
                    item["updated_at"] = now_str
        elif action == "reset_checks":
            for item in data.get("checklist", []):
                item["done"] = False
                item.pop("updated_at", None)
        elif action == "add_check":
            txt = str(payload.get("text") or "").strip()[:90]
            if txt:
                data.setdefault("checklist", []).append({
                    "id": f"chk_{int(time.time() * 1000)}",
                    "text": txt,
                    "done": False
                })
        elif action == "del_check":
            cid = str(payload.get("id") or "")
            data["checklist"] = [x for x in data.get("checklist", []) if x.get("id") != cid]
        elif action == "add_note":
            txt = str(payload.get("text") or "").strip()[:220]
            if txt:
                notes = data.setdefault("notes", [])
                notes.insert(0, {
                    "id": f"note_{int(time.time() * 1000)}",
                    "text": txt,
                    "time": now_str
                })
                data["notes"] = notes[:25]
        elif action == "del_note":
            nid = str(payload.get("id") or "")
            data["notes"] = [x for x in data.get("notes", []) if x.get("id") != nid]
        else:
            return JSONResponse(status_code=400, content={"success": False, "error": "Onbekende actie"})

        _save_lab_notes(ctx, data)
        return JSONResponse(content={"success": True, "data": data})
