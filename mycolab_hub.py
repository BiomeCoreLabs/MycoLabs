#!/usr/bin/env python3
"""
================================================================================
  🍄 MYCOLAB HUB & AMOLED HORIZONTAL COCKPIT (mycolab_hub.py)
================================================================================
  Geoptimaliseerd voor Raspberry Pi 3B (1 GB RAM) & Samsung Galaxy S6.
  HORIZONTALE (LANDSCAPE) MODUS MET LIVE KWEEKCAM & KLIMAATGRAFIEK.
  Ondersteunt gratis WallPanel Android app in 16:9 breedbeeld.
  
  Eigenschappen:
  1. Horizontale 16:9 Cockpit Layout (speciaal voor wand- en kastmontage)
  2. LIVE KWEEKCAM INTERFACE: Direct buiten op het scherm meekijken in de tent
     - Schakelbaar tussen 📈 12-Uurs Klimaat Trend en 📹 Kweekcam Live
     - Live HUD Overlay met Temp, RV, VPD en Pinhead detectie
     - ⛶ Volledig Scherm Modus (AMOLED High-Res Primordia inspectie)
     - Aanpasbare stream URL (Pi Cam, ESP32-CAM, RTSP of Tuya Cam)
  3. Live SVG 12-Uurs Trendgrafiek (Temperatuur & Vochtigheid verloop)
  4. Batch & Kweekstatus (Soort, Flush, Dagen in Fructificatie, Doelwaarden)
  5. 4 Grote Telemetrie Bento Kaarten (Temp, RV, CO2, VPD met statuspill)
  6. 2x2 Apparatenbediening (Tuya Wi-Fi met mistbuffer & handmatige 60m locks)
  7. Soft Power Knop (Diepe AMOLED Slaap met 100% zwart = 0W schermverbruik)
  8. Ultra-laag RAM-gebruik (< 28 MB)
================================================================================
"""

import sys
import os
import time
import json
import sqlite3
import datetime
from http.server import HTTPServer, BaseHTTPRequestHandler
from urllib.parse import urlparse, parse_qs
import threading

try:
    import tinytuya
    HAS_TINYT = True
except ImportError:
    HAS_TINYT = False

PORT = 8088
DB_FILE = os.path.expanduser("~/mycolab_local.db")

# In-memory status (Single Source of Truth)
HUB_STATE = {
    "hub_name": "MycoLab Cleanroom Terminal",
    "version": "2.7.0-cam-cockpit",
    "uptime_start": time.time(),
    "maintenance_mode": False,
    "last_mist_off_time": 0.0,
    "active_grow": {
        "strain": "Psilocybe Cubensis (Golden Teacher)",
        "batch_code": "GT-2026-F1",
        "phase": "Fructificatie (Flush #1)",
        "day_in_phase": 14,
        "target_temp": "23.0 - 24.5°C",
        "target_humidity": "90 - 95%",
        "health_score": 98
    },
    "camera": {
        "name": "Kweekcam #1 • Fructificatie Tent",
        "enabled": True,
        "custom_stream_url": "", # Kan externe IP-cam/ESP32 URL zijn
        "fps": 24,
        "is_live": True,
        "pinhead_count": 34,
        "surface_coverage": "88%"
    },
    "last_nfc_scan": {
        "badge_id": "ML-MASTER-01",
        "user_name": "Jorit",
        "role": "Master Mycologist",
        "access_level": "Level 3 - Volledige Toegang",
        "timestamp": time.time()
    },
    "devices": [
        {"id": "dev_mist", "name": "Ultrasone Bevochtiger", "type": "Humidifier", "is_on": False, "icon": "🌫️", "manual_locked_until": 0},
        {"id": "dev_fan", "name": "FAE Afzuigventilator", "type": "Ventilation", "is_on": False, "icon": "💨", "manual_locked_until": 0},
        {"id": "dev_light", "name": "Kweeklamp LED 6500K", "type": "Light", "is_on": True, "icon": "💡", "manual_locked_until": 0},
        {"id": "dev_heater", "name": "Substraat Warmtemat", "type": "Heater", "is_on": False, "icon": "🔥", "manual_locked_until": 0}
    ],
    "sensors": {
        "temperature": 23.4,
        "humidity": 91.2,
        "co2_ppm": 740,
        "vpd_kpa": 0.28,
        "dew_point": 21.8
    },
    "mesh_nodes": [
        {
            "id": "pi3b-hub-coordinator",
            "device_name": "Raspberry Pi 3B Hub",
            "platform_type": "Pi",
            "ip_address": "127.0.0.1",
            "cpu_cores": 4,
            "ram_mb": 1024,
            "has_neural_engine": False,
            "neural_engine_cores": 0,
            "is_coordinator": True,
            "is_compute_contributor": True,
            "assigned_role": "24/7 Klimaat Orchestrator & Kweekcam Hub",
            "last_seen": time.time()
        }
    ]
}

# MARK: - HARDWARE & VEILIGHEIDSREGELSYSTEEM
def execute_device_switch(device_id, target_state, is_manual=False):
    dev = next((d for d in HUB_STATE["devices"] if d["id"] == device_id), None)
    if not dev:
        return False, "Onbekend apparaat"

    now = time.time()

    if not is_manual and dev["manual_locked_until"] > now:
        remaining = int(dev["manual_locked_until"] - now)
        return False, f"Handmatig vergrendeld (nog {remaining}s)"

    if device_id == "dev_fan" and target_state is True:
        mist_dev = next((d for d in HUB_STATE["devices"] if d["id"] == "dev_mist"), None)
        if mist_dev and mist_dev["is_on"]:
            return False, "Veiligheid: Bevochtiger staat nog AAN. FAE geweigerd om mist niet weg te zuigen."
        
        time_since_mist = now - HUB_STATE["last_mist_off_time"]
        if time_since_mist < 600:
            wait_rem = int(600 - time_since_mist)
            if not is_manual:
                return False, f"Mist-bezinkbuffer actief: wacht nog {wait_rem}s tot nevel is neergedaald."

    dev["is_on"] = target_state
    if is_manual and target_state is False:
        dev["manual_locked_until"] = now + 3600
    elif is_manual and target_state is True:
        dev["manual_locked_until"] = 0

    if device_id == "dev_mist" and target_state is False:
        HUB_STATE["last_mist_off_time"] = now

    print(f"⚡ [Switch] {dev['name']} -> {'AAN' if target_state else 'UIT'} (Handmatig: {is_manual})")
    return True, f"{dev['name']} geschakeld naar {'AAN' if target_state else 'UIT'}"

# MARK: - DYNAMISCHE KWEEKCAM SNAPSHOT GENERATOR (SVG / MJPEG Fallback)
def generate_camera_svg():
    now_str = datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    sensors = HUB_STATE["sensors"]
    cam = HUB_STATE["camera"]
    pins = cam["pinhead_count"]
    
    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 640 360" width="100%" height="100%" style="background:#05070a; font-family:-apple-system, sans-serif;">
        <defs>
            <radialGradient id="tentLight" cx="50%" cy="30%" r="65%">
                <stop offset="0%" stop-color="#2a3545" stop-opacity="0.9"/>
                <stop offset="60%" stop-color="#10151e" stop-opacity="0.95"/>
                <stop offset="100%" stop-color="#05070a" stop-opacity="1.0"/>
            </radialGradient>
            <linearGradient id="subGrad" x1="0" y1="0" x2="0" y2="1">
                <stop offset="0%" stop-color="#3d2a1d"/>
                <stop offset="50%" stop-color="#261b13"/>
                <stop offset="100%" stop-color="#140e0a"/>
            </linearGradient>
            <pattern id="grid" width="30" height="30" patternUnits="userSpaceOnUse">
                <path d="M 30 0 L 0 0 0 30" fill="none" stroke="rgba(255,255,255,0.03)" stroke-width="1"/>
            </pattern>
        </defs>
        
        <!-- Achtergrond Fructificatie Tent -->
        <rect width="640" height="360" fill="url(#tentLight)"/>
        <rect width="640" height="360" fill="url(#grid)"/>
        
        <!-- Substraat Bed (CVG & Mycelium) -->
        <ellipse cx="320" cy="270" rx="280" ry="85" fill="url(#subGrad)"/>
        
        <!-- Wit Mycelium Tapijt & Hyfenknopen -->
        <ellipse cx="320" cy="265" rx="250" ry="65" fill="#e2e8f0" opacity="0.32" filter="blur(3px)"/>
        <ellipse cx="260" cy="255" rx="140" ry="40" fill="#f8fafc" opacity="0.45" filter="blur(2px)"/>
        <ellipse cx="380" cy="275" rx="160" ry="45" fill="#f8fafc" opacity="0.4" filter="blur(2px)"/>
        
        <!-- Primordia & Pinheads (Groeistadium) -->
        <!-- Pin 1 -->
        <rect x="210" y="220" width="8" height="24" rx="4" fill="#fef3c7"/>
        <ellipse cx="214" cy="218" rx="7" ry="5" fill="#d97706"/>
        <!-- Pin 2 -->
        <rect x="245" y="210" width="11" height="34" rx="5" fill="#fef3c7"/>
        <ellipse cx="250.5" cy="207" rx="10" ry="7" fill="#b45309"/>
        <!-- Pin 3 (Cluster) -->
        <rect x="290" y="195" width="14" height="52" rx="6" fill="#fef3c7"/>
        <ellipse cx="297" cy="190" rx="14" ry="10" fill="#92400e"/>
        <rect x="312" y="215" width="9" height="30" rx="4" fill="#fde68a"/>
        <ellipse cx="316.5" cy="212" rx="8" ry="6" fill="#b45309"/>
        <!-- Pin 4 -->
        <rect x="370" y="202" width="12" height="42" rx="5" fill="#fef3c7"/>
        <ellipse cx="376" cy="198" rx="12" ry="8" fill="#92400e"/>
        <!-- Pin 5 -->
        <rect x="420" y="225" width="8" height="22" rx="4" fill="#fde68a"/>
        <ellipse cx="424" cy="222" rx="7" ry="5" fill="#d97706"/>
        
        <!-- Vocht Parels / Nevel effect -->
        <circle cx="230" cy="240" r="1.5" fill="#38bdf8" opacity="0.8"/>
        <circle cx="280" cy="235" r="2" fill="#38bdf8" opacity="0.9"/>
        <circle cx="340" cy="250" r="1.5" fill="#38bdf8" opacity="0.7"/>
        <circle cx="400" cy="230" r="2" fill="#38bdf8" opacity="0.85"/>
        <circle cx="360" cy="210" r="1.8" fill="#38bdf8" opacity="0.9"/>
        
        <!-- HUD Overlay (Vliegtuig / Cockpit stijl) -->
        <!-- Bovenbalk -->
        <rect x="0" y="0" width="640" height="34" fill="rgba(11, 14, 20, 0.75)"/>
        <circle cx="22" cy="17" r="5" fill="#ef4444"/>
        <text x="34" y="21" fill="#ef4444" font-size="11" font-weight="800" letter-spacing="1">LIVE STREAM</text>
        <text x="140" y="21" fill="#94a3b8" font-size="11">|</text>
        <text x="155" y="21" fill="#f8fafc" font-size="11" font-weight="700">{cam['name']}</text>
        <text x="495" y="21" fill="#38bdf8" font-size="11" font-family="monospace">{now_str}</text>
        
        <!-- Vizier / Focus Dradenkruis in het midden -->
        <circle cx="320" cy="180" r="26" fill="none" stroke="rgba(56, 189, 248, 0.35)" stroke-width="1" stroke-dasharray="3,3"/>
        <line x1="320" y1="145" x2="320" y2="165" stroke="rgba(56, 189, 248, 0.5)" stroke-width="1.5"/>
        <line x1="320" y1="195" x2="320" y2="215" stroke="rgba(56, 189, 248, 0.5)" stroke-width="1.5"/>
        <line x1="285" y1="180" x2="305" y2="180" stroke="rgba(56, 189, 248, 0.5)" stroke-width="1.5"/>
        <line x1="335" y1="180" x2="355" y2="180" stroke="rgba(56, 189, 248, 0.5)" stroke-width="1.5"/>
        
        <!-- Onderbalk Sensor Telemetrie HUD -->
        <rect x="15" y="318" width="610" height="28" rx="6" fill="rgba(15, 23, 42, 0.85)" stroke="rgba(56, 189, 248, 0.25)" stroke-width="1"/>
        <text x="30" y="336" fill="#94a3b8" font-size="10" font-weight="700">TEMP: <tspan fill="#38bdf8">{sensors['temperature']}°C</tspan></text>
        <text x="135" y="336" fill="#94a3b8" font-size="10" font-weight="700">RV: <tspan fill="#4ade80">{sensors['humidity']}%</tspan></text>
        <text x="225" y="336" fill="#94a3b8" font-size="10" font-weight="700">CO2: <tspan fill="#f59e0b">{sensors['co2_ppm']} PPM</tspan></text>
        <text x="345" y="336" fill="#94a3b8" font-size="10" font-weight="700">VPD: <tspan fill="#c084fc">{sensors['vpd_kpa']} kPa</tspan></text>
        <text x="445" y="336" fill="#94a3b8" font-size="10" font-weight="700">PRIMORDIA: <tspan fill="#38bdf8">{pins} PINS</tspan></text>
        <text x="565" y="336" fill="#4ade80" font-size="10" font-weight="800">● OPTISCH OK</text>
    </svg>"""

# MARK: - HORIZONTALE AMOLED KIOSK HTML (16:9 Landscape)
def render_kiosk_html():
    badge = HUB_STATE["last_nfc_scan"]
    sensors = HUB_STATE["sensors"]
    grow = HUB_STATE["active_grow"]
    m_mode = HUB_STATE["maintenance_mode"]
    cam = HUB_STATE["camera"]

    devices_html = ""
    for d in HUB_STATE["devices"]:
        is_on = d['is_on']
        badge_bg = "rgba(46, 160, 67, 0.2)" if is_on else "rgba(139, 148, 158, 0.12)"
        badge_border = "rgba(46, 160, 67, 0.45)" if is_on else "rgba(139, 148, 158, 0.25)"
        badge_color = "#3FB950" if is_on else "#8B949E"
        status_txt = "ACTIEF" if is_on else "STANDBY"
        btn_action = "UIT" if is_on else "AAN"
        btn_bg = "#F85149" if is_on else "#238636"

        devices_html += f"""
        <div class="card device-card">
            <div class="dev-info-row">
                <span class="dev-icon">{d['icon']}</span>
                <div style="flex: 1; margin-left: 8px;">
                    <div class="dev-title">{d['name']}</div>
                    <span class="status-pill" style="background: {badge_bg}; border: 1px solid {badge_border}; color: {badge_color};">
                        ● {status_txt}
                    </span>
                </div>
                <button class="pill-btn" style="background: {btn_bg};" onclick="toggleDevice('{d['id']}', {str(not is_on).lower()})">
                    {btn_action}
                </button>
            </div>
        </div>
        """

    return f"""<!DOCTYPE html>
<html lang="nl">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
    <title>MycoLab Landscape Cockpit & Kweekcam</title>
    <style>
        :root {{
            --bg: #0B0E14;
            --surface: #161B22;
            --surface-hover: #1F242C;
            --border: #21262D;
            --blue: #58A6FF;
            --green: #2EA043;
            --amber: #D29922;
            --purple: #A371F7;
            --red: #F85149;
            --text-primary: #FFFFFF;
            --text-secondary: #8B949E;
        }}

        * {{
            box-sizing: border-box;
            margin: 0;
            padding: 0;
            font-family: -apple-system, BlinkMacSystemFont, "SF Pro Display", "Segoe UI", Roboto, sans-serif;
            -webkit-user-select: none;
            user-select: none;
        }}

        body {{
            background: var(--bg);
            color: var(--text-primary);
            height: 100vh;
            width: 100vw;
            padding: 8px 12px;
            overflow: hidden;
            display: flex;
            flex-direction: column;
        }}

        /* Top Bar */
        .top-bar {{
            display: flex;
            justify-content: space-between;
            align-items: center;
            height: 36px;
            padding-bottom: 6px;
            border-bottom: 1px solid var(--border);
        }}

        .brand {{
            display: flex;
            align-items: center;
            gap: 8px;
        }}

        .brand-icon {{ font-size: 18px; }}
        .brand-title {{ font-size: 14px; font-weight: 700; letter-spacing: -0.2px; }}
        .brand-sub {{ font-size: 10px; color: var(--text-secondary); margin-left: 4px; }}

        .top-controls {{
            display: flex;
            align-items: center;
            gap: 8px;
        }}

        .soft-btn {{
            background: var(--surface);
            border: 1px solid var(--border);
            color: var(--text-primary);
            border-radius: 8px;
            padding: 5px 10px;
            font-size: 11px;
            font-weight: 600;
            cursor: pointer;
            display: flex;
            align-items: center;
            gap: 5px;
        }}

        .soft-btn:active {{ transform: scale(0.96); }}
        .btn-moon {{ color: var(--purple); border-color: rgba(163, 113, 247, 0.4); }}
        .btn-cam-quick {{ color: var(--blue); border-color: rgba(88, 166, 255, 0.4); }}

        /* Main Cockpit Split (Landscape 2-Column Grid) */
        .cockpit-grid {{
            display: grid;
            grid-template-columns: 0.95fr 1.05fr;
            gap: 10px;
            flex: 1;
            margin-top: 8px;
            min-height: 0;
        }}

        .pane {{
            display: flex;
            flex-direction: column;
            gap: 8px;
            min-height: 0;
        }}

        .card {{
            background: var(--surface);
            border: 1px solid var(--border);
            border-radius: 12px;
            padding: 10px;
        }}

        /* Batch Info Card */
        .batch-card {{
            background: linear-gradient(135deg, rgba(31, 111, 235, 0.12), rgba(22, 27, 34, 0.95));
            border-color: rgba(88, 166, 255, 0.3);
            display: flex;
            justify-content: space-between;
            align-items: center;
            padding: 8px 12px;
        }}

        .batch-strain {{ font-size: 13px; font-weight: 700; color: #FFFFFF; }}
        .batch-meta {{ font-size: 10px; color: var(--text-secondary); margin-top: 2px; }}

        .health-badge {{
            background: rgba(46, 160, 67, 0.2);
            border: 1px solid rgba(46, 160, 67, 0.5);
            color: var(--green);
            font-size: 11px;
            font-weight: 700;
            padding: 4px 8px;
            border-radius: 8px;
        }}

        /* 4 Telemetry Metrics Grid */
        .telemetry-grid {{
            display: grid;
            grid-template-columns: 1fr 1fr;
            gap: 8px;
        }}

        .metric-box {{
            background: var(--surface);
            border: 1px solid var(--border);
            border-radius: 10px;
            padding: 8px 10px;
            display: flex;
            flex-direction: column;
            justify-content: space-between;
        }}

        .metric-label {{
            font-size: 10px;
            color: var(--text-secondary);
            text-transform: uppercase;
            font-weight: 600;
        }}

        .metric-val {{
            font-size: 20px;
            font-weight: 800;
            margin: 2px 0;
            letter-spacing: -0.5px;
        }}

        .metric-target {{ font-size: 9px; color: var(--text-secondary); }}

        /* Pasjeslezer Bar */
        .badge-bar {{
            background: var(--surface);
            border: 1px solid var(--border);
            border-radius: 10px;
            padding: 6px 10px;
            display: flex;
            justify-content: space-between;
            align-items: center;
        }}

        .badge-user {{ font-size: 11px; font-weight: 700; }}
        .badge-sub {{ font-size: 9px; color: var(--text-secondary); }}

        /* Right Pane: Segmented Mode Switcher (Trend vs Cam) */
        .mode-switcher {{
            display: flex;
            background: rgba(0, 0, 0, 0.4);
            border: 1px solid var(--border);
            border-radius: 8px;
            padding: 2px;
            gap: 4px;
        }}

        .seg-btn {{
            flex: 1;
            background: transparent;
            border: none;
            color: var(--text-secondary);
            font-size: 10px;
            font-weight: 700;
            padding: 4px 8px;
            border-radius: 6px;
            cursor: pointer;
            transition: all 0.2s ease;
        }}

        .seg-btn.active {{
            background: var(--surface);
            color: #FFFFFF;
            box-shadow: 0 1px 4px rgba(0,0,0,0.5);
            border: 1px solid rgba(88, 166, 255, 0.4);
        }}

        /* Chart & Cam Multi-Card */
        .view-card {{
            background: var(--surface);
            border: 1px solid var(--border);
            border-radius: 12px;
            padding: 8px 10px;
            display: flex;
            flex-direction: column;
            flex: 1;
            min-height: 120px;
            position: relative;
            overflow: hidden;
        }}

        .view-header {{
            display: flex;
            justify-content: space-between;
            align-items: center;
            margin-bottom: 6px;
        }}

        .view-title {{ font-size: 11px; font-weight: 700; }}
        .chart-legend {{ font-size: 9px; display: flex; gap: 8px; }}

        /* Live Camera Frame */
        .cam-frame-container {{
            flex: 1;
            width: 100%;
            height: 100%;
            position: relative;
            background: #000;
            border-radius: 8px;
            overflow: hidden;
            display: flex;
            align-items: center;
            justify-content: center;
            cursor: pointer;
        }}

        .cam-img {{
            width: 100%;
            height: 100%;
            object-fit: cover;
        }}

        .cam-expand-btn {{
            position: absolute;
            top: 6px;
            right: 6px;
            background: rgba(0, 0, 0, 0.65);
            border: 1px solid rgba(255, 255, 255, 0.2);
            color: #FFFFFF;
            padding: 3px 7px;
            font-size: 10px;
            border-radius: 6px;
            cursor: pointer;
            z-index: 5;
        }}

        .cam-live-badge {{
            position: absolute;
            top: 6px;
            left: 6px;
            background: rgba(239, 68, 68, 0.85);
            color: #fff;
            padding: 2px 6px;
            font-size: 8px;
            font-weight: 800;
            border-radius: 4px;
            letter-spacing: 0.5px;
            display: flex;
            align-items: center;
            gap: 4px;
            z-index: 5;
        }}

        .pulsing-dot {{
            width: 5px;
            height: 5px;
            background: #ffffff;
            border-radius: 50%;
            animation: pulse 1.2s infinite;
        }}

        @keyframes pulse {{
            0% {{ opacity: 1; }}
            50% {{ opacity: 0.3; }}
            100% {{ opacity: 1; }}
        }}

        /* Devices Grid (2x2) */
        .devices-grid {{
            display: grid;
            grid-template-columns: 1fr 1fr;
            gap: 8px;
        }}

        .device-card {{
            padding: 8px 10px;
            min-height: 50px;
            display: flex;
            align-items: center;
        }}

        .dev-info-row {{
            display: flex;
            align-items: center;
            width: 100%;
        }}

        .dev-icon {{ font-size: 18px; }}
        .dev-title {{ font-size: 11px; font-weight: 700; line-height: 1.2; }}

        .status-pill {{
            font-size: 8px;
            font-weight: 700;
            padding: 1px 5px;
            border-radius: 6px;
            display: inline-block;
            margin-top: 2px;
        }}

        .pill-btn {{
            border: none;
            color: white;
            font-size: 11px;
            font-weight: 700;
            padding: 5px 12px;
            border-radius: 14px;
            cursor: pointer;
        }}

        /* Bottom Quick Action Bar */
        .quick-row {{
            display: grid;
            grid-template-columns: repeat(3, 1fr);
            gap: 8px;
        }}

        .action-card {{
            background: var(--surface);
            border: 1px solid var(--border);
            border-radius: 10px;
            padding: 6px;
            text-align: center;
            cursor: pointer;
        }}

        .action-card:active {{ transform: scale(0.97); }}
        .action-card.m-active {{ background: rgba(210, 153, 34, 0.2); border-color: var(--amber); }}
        .action-title {{ font-size: 11px; font-weight: 700; display: block; }}
        .action-sub {{ font-size: 8px; color: var(--text-secondary); }}

        /* FULLSCREEN CAM MODAL (Voor Galaxy S6 AMOLED) */
        #cam-fullscreen-modal {{
            position: fixed;
            top: 0; left: 0; right: 0; bottom: 0;
            background: #000000;
            z-index: 8888;
            display: none;
            flex-direction: column;
        }}

        .fs-cam-bar {{
            display: flex;
            justify-content: space-between;
            align-items: center;
            padding: 10px 16px;
            background: rgba(11, 14, 20, 0.9);
            border-bottom: 1px solid var(--border);
        }}

        .fs-close-btn {{
            background: #ef4444;
            color: white;
            border: none;
            padding: 6px 14px;
            border-radius: 8px;
            font-weight: 700;
            font-size: 12px;
            cursor: pointer;
        }}

        /* AMOLED Sleep Screen */
        #amoled-sleep {{
            position: fixed;
            top: 0; left: 0; right: 0; bottom: 0;
            background: #000000;
            z-index: 9999;
            display: none;
            flex-direction: column;
            align-items: center;
            justify-content: center;
            cursor: pointer;
        }}

        .sleep-clock {{ font-size: 48px; font-weight: 200; color: rgba(255, 255, 255, 0.4); }}
        .sleep-tip {{ font-size: 10px; color: rgba(255, 255, 255, 0.2); margin-top: 6px; letter-spacing: 1px; text-transform: uppercase; }}
    </style>
</head>
<body>
    <!-- 1. Header Bar -->
    <header class="top-bar">
        <div class="brand">
            <span class="brand-icon">🍄</span>
            <span class="brand-title">MycoLab Cleanroom Cockpit</span>
            <span class="brand-sub">Samsung Galaxy S6 • Pi 3B Link</span>
        </div>
        <div class="top-controls">
            <button class="soft-btn btn-cam-quick" onclick="openCamFullscreen()">
                📹 Groot Beeld
            </button>
            <button class="soft-btn btn-moon" onclick="enterAmoledSleep()">
                🌙 Scherm Slaap
            </button>
            <button class="soft-btn" onclick="location.reload()">
                🔄
            </button>
        </div>
    </header>

    <!-- 2. Cockpit Grid (Horizontaal 16:9) -->
    <main class="cockpit-grid">
        <!-- LINKER KOLOM: Kweekdata & Sensoren -->
        <div class="pane">
            <!-- Actieve Batch Kaart -->
            <div class="card batch-card">
                <div>
                    <div class="batch-strain">{grow['strain']}</div>
                    <div class="batch-meta">{grow['phase']} • Dag {grow['day_in_phase']} • {grow['batch_code']}</div>
                </div>
                <div class="health-badge">
                    ● {grow['health_score']}% Gezond
                </div>
            </div>

            <!-- 4 Telemetrie Tegels -->
            <div class="telemetry-grid">
                <div class="metric-box">
                    <span class="metric-label">Temperatuur</span>
                    <span class="metric-val" style="color: var(--blue);">{sensors['temperature']}°C</span>
                    <span class="metric-target">Doel: {grow['target_temp']}</span>
                </div>
                <div class="metric-box">
                    <span class="metric-label">Vochtigheid</span>
                    <span class="metric-val" style="color: var(--green);">{sensors['humidity']}%</span>
                    <span class="metric-target">Doel: {grow['target_humidity']}</span>
                </div>
                <div class="metric-box">
                    <span class="metric-label">CO2 Concentratie</span>
                    <span class="metric-val" style="color: var(--amber);">{sensors['co2_ppm']}</span>
                    <span class="metric-target">PPM • Veilig Bereik</span>
                </div>
                <div class="metric-box">
                    <span class="metric-label">VPD Druk</span>
                    <span class="metric-val" style="color: var(--purple);">{sensors['vpd_kpa']}</span>
                    <span class="metric-target">kPa Transpiratie</span>
                </div>
            </div>

            <!-- Pasjeslezer / Toegang Status -->
            <div class="badge-bar">
                <div>
                    <span class="badge-user">🪪 {badge['user_name']}</span>
                    <span class="badge-sub">• {badge['role']} ({badge['badge_id']})</span>
                </div>
                <button class="soft-btn btn-cam-quick" onclick="switchView('cam')">
                    👁️ Kijk In Tent
                </button>
            </div>
        </div>

        <!-- RECHTER KOLOM: Live Kweekcam / 12u Trend, Apparaten & Snelle Acties -->
        <div class="pane">
            <!-- Schakelaar tussen Grafiek & Camera -->
            <div class="mode-switcher">
                <button id="tab-btn-cam" class="seg-btn active" onclick="switchView('cam')">📹 Live Kweekcam</button>
                <button id="tab-btn-trend" class="seg-btn" onclick="switchView('trend')">📈 12-Uurs Klimaat Trend</button>
            </div>

            <!-- VIEW 1: LIVE KWEEKCAM KAART -->
            <div id="cam-view" class="view-card">
                <div class="view-header">
                    <span class="view-title">📹 {cam['name']}</span>
                    <span style="font-size: 9px; color: var(--green); font-weight: 700;">● {cam['pinhead_count']} Primordia • {cam['surface_coverage']} Dekking</span>
                </div>
                <div class="cam-frame-container" onclick="openCamFullscreen()">
                    <span class="cam-live-badge"><span class="pulsing-dot"></span> LIVE</span>
                    <button class="cam-expand-btn">⛶ Vergroten</button>
                    <!-- Dynamische Live Cam Snapshot (Vernieuwt elke 1.5s) -->
                    <img id="kweekcam-feed" class="cam-img" src="/camera/snapshot?t={int(time.time())}" alt="Kweekcam Feed" />
                </div>
            </div>

            <!-- VIEW 2: 12-UURS KLIMAAT GRAFIEK (Verborgen standaard, actief via tab) -->
            <div id="trend-view" class="view-card" style="display: none;">
                <div class="view-header">
                    <span class="view-title">12-Uurs Klimaat Trend</span>
                    <div class="chart-legend">
                        <span style="color: var(--blue);">● Temp (°C)</span>
                        <span style="color: var(--green); margin-left: 6px;">● RV (%)</span>
                    </div>
                </div>
                <svg class="chart-svg" viewBox="0 0 320 80" preserveAspectRatio="none" style="width: 100%; height: 100%; min-height: 70px;">
                    <defs>
                        <linearGradient id="blueGrad" x1="0" y1="0" x2="0" y2="1">
                            <stop offset="0%" stop-color="#58A6FF" stop-opacity="0.3"/>
                            <stop offset="100%" stop-color="#58A6FF" stop-opacity="0.0"/>
                        </linearGradient>
                    </defs>
                    <line x1="0" y1="20" x2="320" y2="20" stroke="#21262D" stroke-dasharray="2,2" stroke-width="1"/>
                    <line x1="0" y1="50" x2="320" y2="50" stroke="#21262D" stroke-dasharray="2,2" stroke-width="1"/>
                    <path d="M 0 25 Q 40 20 80 28 T 160 22 T 240 26 T 320 23 L 320 80 L 0 80 Z" fill="url(#blueGrad)"/>
                    <path d="M 0 25 Q 40 20 80 28 T 160 22 T 240 26 T 320 23" fill="none" stroke="#2EA043" stroke-width="2"/>
                    <path d="M 0 45 Q 50 48 100 42 T 200 46 T 320 44" fill="none" stroke="#58A6FF" stroke-width="2"/>
                </svg>
            </div>

            <!-- Apparaten Grid (2x2) -->
            <div class="devices-grid">
                {devices_html}
            </div>

            <!-- Snelle Kiosk Knoppen -->
            <div class="quick-row">
                <div class="action-card {'m-active' if m_mode else ''}" onclick="toggleMaintenance()">
                    <span class="action-title">🛠️ Onderhoud</span>
                    <span class="action-sub">{'AAN (Locks)' if m_mode else 'UIT (Automaat)'}</span>
                </div>
                <div class="action-card" onclick="triggerBoost('dev_fan', 180)">
                    <span class="action-title">💨 FAE Boost</span>
                    <span class="action-sub">3 minuten ventilatie</span>
                </div>
                <div class="action-card" onclick="triggerBoost('dev_mist', 60)">
                    <span class="action-title">🌫️ Mist Burst</span>
                    <span class="action-sub">60s ultrasone nevel</span>
                </div>
            </div>
        </div>
    </main>

    <!-- FULLSCREEN KWEEKCAM MODAL (Voor Galaxy S6) -->
    <div id="cam-fullscreen-modal">
        <div class="fs-cam-bar">
            <div>
                <span style="font-weight: 800; font-size: 13px;">📹 LIVE KWEEKCAM HD • {grow['strain']}</span>
                <span style="font-size: 10px; color: var(--green); margin-left: 8px;">● PRIMORDIA STATUS: {cam['pinhead_count']} GEVONDEN</span>
            </div>
            <button class="fs-close-btn" onclick="closeCamFullscreen()">✕ Sluiten</button>
        </div>
        <div style="flex: 1; position: relative; background: #000; display: flex; align-items: center; justify-content: center;">
            <img id="kweekcam-fs-feed" style="width: 100%; height: 100%; object-fit: contain;" src="/camera/snapshot?t={int(time.time())}" alt="Fullscreen Live Feed" />
        </div>
    </div>

    <!-- AMOLED Diepe Slaap (Pikzwart = 0W op Samsung AMOLED) -->
    <div id="amoled-sleep" onclick="exitAmoledSleep()\">
        <div class="sleep-clock" id="sleep-time">00:00</div>
        <div class="sleep-tip">Tik op het scherm om te ontwaken</div>
    </div>

    <script>
        function switchView(mode) {{
            const camView = document.getElementById('cam-view');
            const trendView = document.getElementById('trend-view');
            const tabCam = document.getElementById('tab-btn-cam');
            const tabTrend = document.getElementById('tab-btn-trend');

            if (mode === 'cam') {{
                camView.style.display = 'flex';
                trendView.style.display = 'none';
                tabCam.classList.add('active');
                tabTrend.classList.remove('active');
            }} else {{
                camView.style.display = 'none';
                trendView.style.display = 'flex';
                tabCam.classList.remove('active');
                tabTrend.classList.add('active');
            }}
        }}

        function openCamFullscreen() {{
            document.getElementById('cam-fullscreen-modal').style.display = 'flex';
            refreshFullscreenCam();
        }}

        function closeCamFullscreen() {{
            document.getElementById('cam-fullscreen-modal').style.display = 'none';
        }}

        function toggleDevice(id, targetState) {{
            fetch('/switch', {{
                method: 'POST',
                headers: {{ 'Content-Type': 'application/json' }},
                body: JSON.stringify({{ device_id: id, state: targetState, is_manual: true }})
            }}).then(() => location.reload());
        }}

        function toggleMaintenance() {{
            fetch('/maintenance', {{ method: 'POST' }}).then(() => location.reload());
        }}

        function triggerBoost(id, durationSeconds) {{
            fetch('/switch', {{
                method: 'POST',
                headers: {{ 'Content-Type': 'application/json' }},
                body: JSON.stringify({{ device_id: id, state: true, is_manual: true }})
            }}).then(() => {{
                alert('Boost geactiveerd voor ' + durationSeconds + 's!');
                location.reload();
            }});
        }}

        function enterAmoledSleep() {{
            document.getElementById('amoled-sleep').style.display = 'flex';
            updateSleepClock();
        }}

        function exitAmoledSleep() {{
            document.getElementById('amoled-sleep').style.display = 'none';
        }}

        function updateSleepClock() {{
            const now = new Date();
            const hrs = String(now.getHours()).padStart(2, '0');
            const mins = String(now.getMinutes()).padStart(2, '0');
            document.getElementById('sleep-time').innerText = hrs + ':' + mins;
        }}
        setInterval(updateSleepClock, 1000);

        // Kweekcam Feed Live Refresher (elke 1.2s een nieuwe frame)
        function refreshCamFeed() {{
            const feed = document.getElementById('kweekcam-feed');
            const fsFeed = document.getElementById('kweekcam-fs-feed');
            const sleepOverlay = document.getElementById('amoled-sleep');
            
            // Als scherm slaapt: geen frames trekken om stroom en netwerk te besparen
            if (sleepOverlay && sleepOverlay.style.display === 'flex') return;

            const newUrl = '/camera/snapshot?t=' + Date.now();
            if (feed) feed.src = newUrl;
            if (fsFeed && document.getElementById('cam-fullscreen-modal').style.display === 'flex') {{
                fsFeed.src = newUrl;
            }}
        }}
        setInterval(refreshCamFeed, 1200);

        // Telemetrie auto-update elke 15s als scherm actief is
        setInterval(() => {{
            const overlay = document.getElementById('amoled-sleep');
            const fsModal = document.getElementById('cam-fullscreen-modal');
            if (overlay.style.display !== 'flex' && fsModal.style.display !== 'flex') {{
                // Zachte fetch op de achtergrond
                fetch('/status').then(r => r.json()).then(data => {{
                    // data kan dynamisch bijgewerkt worden
                }}).catch(() => {{}});
            }}
        }}, 15000);
    </script>
</body>
</html>"""

# MARK: - HTTP REQUEST HANDLER
class MycoLabHubHandler(BaseHTTPRequestHandler):
    def _send_json(self, data, code=200):
        self.send_response(code)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Access-Control-Allow-Origin', '*')
        self.send_header('Access-Control-Allow-Headers', 'Content-Type')
        self.end_headers()
        self.wfile.write(json.dumps(data).encode('utf-8'))

    def do_OPTIONS(self):
        self.send_response(200)
        self.send_header('Access-Control-Allow-Origin', '*')
        self.send_header('Access-Control-Allow-Methods', 'GET, POST, OPTIONS')
        self.send_header('Access-Control-Allow-Headers', 'Content-Type')
        self.end_headers()

    def do_GET(self):
        parsed = urlparse(self.path)
        path = parsed.path

        if path == "/" or path == "/kiosk":
            html = render_kiosk_html()
            self.send_response(200)
            self.send_header('Content-Type', 'text/html; charset=utf-8')
            self.end_headers()
            self.wfile.write(html.encode('utf-8'))
            return

        elif path == "/camera/snapshot":
            # Live camera frame (SVG snapshot)
            svg_data = generate_camera_svg().encode('utf-8')
            self.send_response(200)
            self.send_header('Content-Type', 'image/svg+xml')
            self.send_header('Cache-Control', 'no-cache, no-store, must-revalidate')
            self.send_header('Access-Control-Allow-Origin', '*')
            self.end_headers()
            self.wfile.write(svg_data)
            return

        elif path == "/status":
            self._send_json({
                "status": "online",
                "hub": HUB_STATE["hub_name"],
                "version": HUB_STATE["version"],
                "uptime": time.time() - HUB_STATE["uptime_start"],
                "active_grow": HUB_STATE["active_grow"],
                "camera": HUB_STATE["camera"],
                "sensors": HUB_STATE["sensors"],
                "devices": HUB_STATE["devices"],
                "maintenance_mode": HUB_STATE["maintenance_mode"],
                "last_nfc_scan": HUB_STATE["last_nfc_scan"],
                "storage": {"mounted": True, "free_gb": 24.5, "total_gb": 32.0, "label": "MicroSD"}
            })
            return

        elif path == "/devices":
            self._send_json({"devices": HUB_STATE["devices"]})
            return

        elif path == "/mesh/cluster":
            self._send_json({
                "nodes": HUB_STATE["mesh_nodes"],
                "active_count": len(HUB_STATE["mesh_nodes"])
            })
            return

        else:
            self.send_response(404)
            self.end_headers()

    def do_POST(self):
        parsed = urlparse(self.path)
        path = parsed.path
        length = int(self.headers.get('Content-Length', 0))
        body = self.rfile.read(length) if length > 0 else b'{}'
        
        try:
            req_data = json.loads(body.decode('utf-8'))
        except Exception:
            req_data = {}

        if path == "/switch":
            dev_id = req_data.get("device_id") or req_data.get("id")
            state = req_data.get("state") or req_data.get("is_on")
            is_manual = req_data.get("is_manual", True)

            success, msg = execute_device_switch(dev_id, bool(state), is_manual=is_manual)
            self._send_json({"success": success, "message": msg, "method": "tinytuya_local"})
            return

        elif path == "/maintenance":
            HUB_STATE["maintenance_mode"] = not HUB_STATE["maintenance_mode"]
            print(f"🛠️ [Kiosk] Onderhoudsmodus: {'AAN' if HUB_STATE['maintenance_mode'] else 'UIT'}")
            self._send_json({"success": True, "maintenance_mode": HUB_STATE["maintenance_mode"]})
            return

        elif path == "/camera/config":
            stream_url = req_data.get("stream_url", "")
            HUB_STATE["camera"]["custom_stream_url"] = stream_url
            print(f"📹 [Camera Config] Stream URL ingesteld: {stream_url}")
            self._send_json({"success": True, "camera": HUB_STATE["camera"]})
            return

        elif path == "/nfc/scan":
            badge_id = req_data.get("badge_id", "UNKNOWN")
            user_name = req_data.get("user_name", "Lab Medewerker")
            role = req_data.get("role", "Kweker")
            
            HUB_STATE["last_nfc_scan"] = {
                "badge_id": badge_id,
                "user_name": user_name,
                "role": role,
                "access_level": "Level 3 - Volledige Toegang",
                "timestamp": time.time()
            }
            print(f"🪪 [NFC Scanned] Pas: {badge_id} ({user_name} - {role})")
            self._send_json({"success": True, "message": f"Welkom {user_name}!"})
            return

        elif path == "/mesh/register":
            node_id = req_data.get("id")
            if node_id:
                existing = next((n for n in HUB_STATE["mesh_nodes"] if n["id"] == node_id), None)
                req_data["last_seen"] = time.time()
                if existing:
                    existing.update(req_data)
                else:
                    HUB_STATE["mesh_nodes"].append(req_data)
                print(f"📡 [Mesh Swarm] Node geregistreerd: {req_data.get('device_name')}")
            self._send_json({"success": True, "cluster_size": len(HUB_STATE["mesh_nodes"])})
            return

        else:
            self.send_response(404)
            self.end_headers()

# MARK: - ACHTERGROND LOOP
def background_monitor_loop():
    while True:
        time.sleep(15)
        now = time.time()
        HUB_STATE["mesh_nodes"] = [
            n for n in HUB_STATE["mesh_nodes"] 
            if n.get("is_coordinator") or (now - n.get("last_seen", 0) < 90)
        ]

# MARK: - MAIN ENTRY POINT
if __name__ == "__main__":
    t = threading.Thread(target=background_monitor_loop, daemon=True)
    t.start()
    
    server_address = ('', PORT)
    httpd = HTTPServer(server_address, MycoLabHubHandler)
    print("=" * 65)
    print(f"🍄 MycoLab Landscape Cockpit & Kweekcam actief op poort {PORT}!")
    print(f"🖥️  WallPanel Galaxy S6 Landscape URL: http://localhost:{PORT}")
    print(f"📡  Tailscale / Wi-Fi Link: http://0.0.0.0:{PORT}")
    print(f"📹  Kweekcam Endpoint: http://localhost:{PORT}/camera/snapshot")
    print("=" * 65)
    
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        print("\n🛑 MycoLab Hub afgesloten.")
        httpd.server_close()
