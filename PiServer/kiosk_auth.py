#!/usr/bin/env python3
"""
MycoLab Cleanroom Web Authentication, NFC Access & Session Security
===================================================================
Protects all Pi Hub web endpoints & browser URLs with PBKDF2-HMAC-SHA256
password verification, NFC Badge tap authentication (iPhone + Android WallPanel),
rate-limiting, and persistent HMAC-signed HttpOnly cookies.
Native MycoLab iOS URLSession clients remain compatible.
"""

import os
import re
import json
import time
import hmac
import hashlib
import secrets
import socket
import threading
from datetime import datetime
from typing import Dict, Any, Optional
from urllib.parse import quote, urlparse, parse_qs
from fastapi import Request, Body
from fastapi.responses import HTMLResponse, JSONResponse, RedirectResponse

DIR = os.path.dirname(os.path.abspath(__file__))
STATIC_DIR = os.path.join(DIR, "static")

SESSION_COOKIE_NAME = "mycolab_session"
SESSION_TTL_SEC = 365 * 24 * 3600  # 1 year for persistent WallPanel / personal browsers
MAX_LOGIN_ATTEMPTS = 5
LOCKOUT_SECONDS = 60

_AUTH_LOCK_MEM: Dict[str, Any] = {}  # ip -> {"fails": [ts, ...], "locked_until": ts}
_NFC_LOCK = threading.Lock()
_PENDING_NFC_GRANT: Optional[Dict[str, Any]] = None
_LAST_NFC_SCAN: Optional[Dict[str, Any]] = None


def _auth_file_path(storage_dir: str) -> str:
    return os.path.join(storage_dir, "kiosk_auth.json")


def _nfc_badges_path(storage_dir: str) -> str:
    return os.path.join(storage_dir, "nfc_badges.json")


def _initial_pw_file_path(storage_dir: str) -> str:
    return os.path.join(storage_dir, "initial_kiosk_password.txt")


def _get_lan_ip() -> str:
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.settimeout(0.4)
        s.connect(("8.8.8.8", 80))
        ip = s.getsockname()[0]
        s.close()
        if ip and not ip.startswith("127."):
            return ip
    except Exception:
        pass
    try:
        ip = socket.gethostbyname(socket.gethostname())
        if ip and not ip.startswith("127."):
            return ip
    except Exception:
        pass
    return "192.168.50.115"


def _is_local_network_ip(ip: str) -> bool:
    if not ip:
        return False
    if ip in ("127.0.0.1", "::1", "localhost"):
        return True
    if ip.startswith("192.168.") or ip.startswith("10."):
        return True
    if ip.startswith("172."):
        try:
            second = int(ip.split(".")[1])
            if 16 <= second <= 31:
                return True
        except Exception:
            pass
    if ip.startswith("100."):
        # Tailscale CGNAT 100.64.0.0/10
        return True
    return False


def _load_nfc_badges(storage_dir: str) -> Dict[str, Dict[str, Any]]:
    path = _nfc_badges_path(storage_dir)
    with _NFC_LOCK:
        if os.path.exists(path):
            try:
                with open(path, "r", encoding="utf-8") as f:
                    data = json.load(f)
                if isinstance(data, dict) and isinstance(data.get("badges"), dict):
                    return data["badges"]
            except Exception as e:
                print(f"⚠️ [Pi NFC] Kon nfc_badges.json niet lezen: {e}")
    return {}


def _save_nfc_badges(storage_dir: str, badges: Dict[str, Dict[str, Any]]):
    os.makedirs(storage_dir, exist_ok=True)
    path = _nfc_badges_path(storage_dir)
    with _NFC_LOCK:
        tmp = path + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump({"badges": badges, "updated_at": datetime.now().strftime("%Y-%m-%d %H:%M:%S")}, f, indent=2)
        os.replace(tmp, path)
        try:
            os.chmod(path, 0o600)
        except Exception:
            pass


def get_last_nfc_scan() -> Optional[Dict[str, Any]]:
    with _NFC_LOCK:
        if _LAST_NFC_SCAN is None:
            return None
        return dict(_LAST_NFC_SCAN)


def _record_nfc_scan_and_grant(
    operator_name: str,
    operator_role: str,
    badge_type: str,
    action_summary: str,
    source: str = "NFC Pas",
) -> Dict[str, Any]:
    global _PENDING_NFC_GRANT, _LAST_NFC_SCAN
    now = time.time()
    claim_id = secrets.token_urlsafe(18)
    scan_info = {
        "operator_name": operator_name or "Operator",
        "operator_role": operator_role or "Mycoloog",
        "type": badge_type or "badge",
        "action_summary": action_summary,
        "message": action_summary,
        "source": source,
        "time": datetime.now().strftime("%H:%M:%S"),
        "date": datetime.now().strftime("%d-%m %H:%M"),
        "unix_ts": int(now),
        "timestamp": int(now),
    }
    grant_info = {
        "claim_id": claim_id,
        "operator_name": scan_info["operator_name"],
        "operator_role": scan_info["operator_role"],
        "type": scan_info["type"],
        "action_summary": action_summary,
        "expires_at": now + 35.0,
        "claimed": False,
    }
    with _NFC_LOCK:
        _LAST_NFC_SCAN = scan_info
        _PENDING_NFC_GRANT = grant_info
    return scan_info


def _execute_nfc_hardware_action(
    action_type: str,
    operator_name: str,
    hub_ctx: Optional[Dict[str, Any]],
) -> str:
    atype = (action_type or "badge").strip().lower()
    if not hub_ctx:
        return "Toegang verleend"

    devices = hub_ctx.get("devices") or {}
    sw_fn = hub_ctx.get("switch_internal")
    ls_fn = hub_ctx.get("load_schedules")
    ss_fn = hub_ctx.get("save_schedules")

    if atype in ("maintenance", "airlock", "onderhoud"):
        if callable(ls_fn) and callable(ss_fn):
            sd = ls_fn()
            currently_active = bool(sd.get("maintenance_mode", False)) and float(sd.get("maintenance_until", 0) or 0) > time.time()
            new_active = not currently_active
            sd["maintenance_mode"] = new_active
            sd["maintenance_until"] = (time.time() + 15 * 60) if new_active else 0
            ss_fn(sd)
            if new_active and callable(sw_fn):
                for d_id, dev in devices.items():
                    if dev.get("is_on") and dev.get("type") in ("Humidifier", "ExhaustFan", "Fan"):
                        try:
                            sw_fn(d_id, False, trigger=f"NFC Airlock ({operator_name})", dev_type=dev.get("type"))
                        except Exception:
                            pass
            return "Airlock Onderhoud AAN (15 min)" if new_active else "Airlock Onderhoud UIT (Hervat)"
        return "Airlock Onderhoud getoggeld"

    if atype in ("fae", "faeboost"):
        if callable(sw_fn):
            for d_id, dev in devices.items():
                if dev.get("type") in ("ExhaustFan", "Fan"):
                    sw_fn(d_id, True, trigger=f"NFC FAE Boost ({operator_name})", dev_type=dev.get("type"))
                    return f"FAE Boost gestart ({dev.get('name', 'Afzuiging')})"
        return "FAE Boost geactiveerd"

    if atype in ("mist", "mistburst"):
        if callable(sw_fn):
            for d_id, dev in devices.items():
                if dev.get("type") == "Humidifier":
                    sw_fn(d_id, True, trigger=f"NFC Mist Burst ({operator_name})", dev_type=dev.get("type"))
                    return f"Mist Burst gestart ({dev.get('name', 'Bevochtiger')})"
        return "Mist Burst geactiveerd"

    if atype in ("light", "lighttoggle"):
        if callable(sw_fn):
            for d_id, dev in devices.items():
                if dev.get("type") == "Light" or "lamp" in str(dev.get("name", "")).lower():
                    target = not bool(dev.get("is_on", False))
                    sw_fn(d_id, target, trigger=f"NFC Lamp ({operator_name})", dev_type=dev.get("type"))
                    return f"Kweeklamp {'AAN' if target else 'UIT'}"
        return "Kweeklamp geschakeld"

    return "Cleanroom toegang verleend"


def _hash_password(password: str, salt_hex: str) -> str:
    dk = hashlib.pbkdf2_hmac(
        "sha256",
        password.encode("utf-8"),
        bytes.fromhex(salt_hex),
        120_000,
    )
    return dk.hex()


def _generate_initial_password() -> str:
    alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
    part1 = "".join(secrets.choice(alphabet) for _ in range(4))
    part2 = "".join(secrets.choice(alphabet) for _ in range(4))
    return f"Myco-{part1}-{part2}"


def ensure_auth_config(storage_dir: str) -> Dict[str, Any]:
    os.makedirs(storage_dir, exist_ok=True)
    path = _auth_file_path(storage_dir)
    if os.path.exists(path):
        try:
            with open(path, "r", encoding="utf-8") as f:
                data = json.load(f)
            if isinstance(data, dict) and data.get("password_hash") and data.get("session_secret"):
                return data
        except Exception as e:
            print(f"⚠️ [Pi Auth] Kon kiosk_auth.json niet lezen: {e}")

    initial_pw = _generate_initial_password()
    salt_hex = secrets.token_hex(16)
    cfg = {
        "password_salt": salt_hex,
        "password_hash": _hash_password(initial_pw, salt_hex),
        "session_secret": secrets.token_hex(32),
        "token_version": 1,
        "created_at": datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
        "updated_at": datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
    }
    tmp_path = path + ".tmp"
    with open(tmp_path, "w", encoding="utf-8") as f:
        json.dump(cfg, f, indent=2)
    os.replace(tmp_path, path)
    try:
        os.chmod(path, 0o600)
    except Exception:
        pass

    pw_note_path = _initial_pw_file_path(storage_dir)
    try:
        with open(pw_note_path, "w", encoding="utf-8") as f:
            f.write(
                f"MycoLab Cleanroom initieel wachtwoord: {initial_pw}\n"
                f"Aangemaakt op: {cfg['created_at']}\n"
                f"Je kunt dit wachtwoord na inloggen direct wijzigen via Instellingen.\n"
            )
        os.chmod(pw_note_path, 0o600)
    except Exception:
        pass

    print(f"🔐 [Pi Auth] Nieuw Cleanroom web-wachtwoord gegenereerd en opgeslagen in {pw_note_path}")
    return cfg


def verify_password(storage_dir: str, password: str) -> bool:
    if not password:
        return False
    cfg = ensure_auth_config(storage_dir)
    expected = cfg.get("password_hash", "")
    salt_hex = cfg.get("password_salt", "")
    if not expected or not salt_hex:
        return False
    actual = _hash_password(password, salt_hex)
    return hmac.compare_digest(actual, expected)


def update_password(storage_dir: str, new_password: str) -> Dict[str, Any]:
    cfg = ensure_auth_config(storage_dir)
    salt_hex = secrets.token_hex(16)
    cfg["password_salt"] = salt_hex
    cfg["password_hash"] = _hash_password(new_password, salt_hex)
    cfg["token_version"] = int(cfg.get("token_version", 1)) + 1
    cfg["updated_at"] = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    path = _auth_file_path(storage_dir)
    tmp_path = path + ".tmp"
    with open(tmp_path, "w", encoding="utf-8") as f:
        json.dump(cfg, f, indent=2)
    os.replace(tmp_path, path)
    try:
        os.chmod(path, 0o600)
    except Exception:
        pass
    pw_note_path = _initial_pw_file_path(storage_dir)
    if os.path.exists(pw_note_path):
        try:
            os.remove(pw_note_path)
        except Exception:
            pass
    return cfg


def create_session_token(storage_dir: str, ttl_sec: int = SESSION_TTL_SEC) -> str:
    cfg = ensure_auth_config(storage_dir)
    exp_ts = int(time.time()) + ttl_sec
    ver = int(cfg.get("token_version", 1))
    nonce = secrets.token_hex(8)
    payload = f"{exp_ts}.{ver}.{nonce}"
    sig = hmac.new(
        cfg["session_secret"].encode("utf-8"),
        payload.encode("utf-8"),
        hashlib.sha256,
    ).hexdigest()
    return f"{payload}.{sig}"


def verify_session_token(storage_dir: str, token: Optional[str]) -> bool:
    if not token or not isinstance(token, str):
        return False
    parts = token.strip().split(".")
    if len(parts) != 4:
        return False
    exp_str, ver_str, nonce, sig = parts
    try:
        exp_ts = int(exp_str)
        ver = int(ver_str)
    except ValueError:
        return False
    if time.time() > exp_ts:
        return False
    cfg = ensure_auth_config(storage_dir)
    if ver != int(cfg.get("token_version", 1)):
        return False
    payload = f"{exp_ts}.{ver}.{nonce}"
    expected_sig = hmac.new(
        cfg["session_secret"].encode("utf-8"),
        payload.encode("utf-8"),
        hashlib.sha256,
    ).hexdigest()
    return hmac.compare_digest(sig, expected_sig)


def is_native_ios_client(request: Request) -> bool:
    """
    Allows existing MycoLab iOS URLSession requests on machine-API routes
    while blocking all web browsers (Safari, Chrome, WallPanel WebView, etc.)
    unless they hold a valid authenticated session cookie.
    """
    ua = (request.headers.get("user-agent") or "").lower()
    accept = (request.headers.get("accept") or "").lower()
    if "text/html" in accept:
        return False
    if request.headers.get("sec-fetch-mode") or request.headers.get("sec-fetch-site"):
        return False
    if any(b in ua for b in ("mozilla/", "chrome/", "safari/", "edg/", "firefox/", "opera/", "wv)")):
        return False
    return "mycolab" in ua or ("cfnetwork/" in ua and "darwin/" in ua)


def _client_ip(request: Request) -> str:
    return (request.client.host if request.client else "unknown") or "unknown"


def _check_rate_limit(ip: str) -> Optional[int]:
    now = time.time()
    rec = _AUTH_LOCK_MEM.get(ip)
    if not rec:
        return None
    locked_until = rec.get("locked_until", 0)
    if locked_until > now:
        return max(1, int(locked_until - now))
    rec["fails"] = [ts for ts in rec.get("fails", []) if now - ts < 300]
    return None


def _record_failed_attempt(ip: str):
    now = time.time()
    rec = _AUTH_LOCK_MEM.setdefault(ip, {"fails": [], "locked_until": 0})
    rec["fails"] = [ts for ts in rec.get("fails", []) if now - ts < 300]
    rec["fails"].append(now)
    if len(rec["fails"]) >= MAX_LOGIN_ATTEMPTS:
        rec["locked_until"] = now + LOCKOUT_SECONDS


def _clear_failed_attempts(ip: str):
    _AUTH_LOCK_MEM.pop(ip, None)


def _safe_next_url(next_url: Optional[str]) -> str:
    if not next_url or not isinstance(next_url, str):
        return "/"
    n = next_url.strip()
    if not n.startswith("/") or n.startswith("//") or n.startswith("/login"):
        return "/"
    return n


def sync_password_from_app(storage_dir: str, new_password: str, updated_ts: float = 0.0) -> Dict[str, Any]:
    """
    Called by the MycoLab iOS app (or database sync) to synchronize the Cleanroom
    web access code automatically across all systems.
    """
    pw = (new_password or "").strip()
    if len(pw) < 6:
        return {"success": False, "changed": False, "error": "Koppelcode moet minimaal 6 tekens zijn."}

    cfg = ensure_auth_config(storage_dir)
    if verify_password(storage_dir, pw):
        return {
            "success": True,
            "changed": False,
            "token_version": int(cfg.get("token_version", 1)),
            "updated_at": cfg.get("updated_at", ""),
        }

    cfg = update_password(storage_dir, pw)
    print(f"🔐 [Pi Auth] Cleanroom koppelcode automatisch gesynchroniseerd vanuit MycoLab app (v{cfg.get('token_version')})")
    return {
        "success": True,
        "changed": True,
        "token_version": int(cfg.get("token_version", 1)),
        "updated_at": cfg.get("updated_at", ""),
    }


def _extract_token_and_action(raw: str, explicit_token: str = "", explicit_action: str = ""):
    tok = (explicit_token or "").strip()
    act = (explicit_action or "").strip()
    clean_raw = re.sub(r"[\x00-\x1f\x7f]+", "", (raw or "")).strip()
    if clean_raw and not tok:
        if "://" in clean_raw:
            try:
                parsed = urlparse(clean_raw)
                qs = parse_qs(parsed.query)
                tok = (qs.get("t") or qs.get("token") or qs.get("id") or [""])[0].strip()
                if not act:
                    act = (qs.get("a") or qs.get("type") or [""])[0].strip()
            except Exception:
                pass
        elif "?" in clean_raw:
            try:
                query_part = clean_raw.split("?", 1)[1]
                qs = parse_qs(query_part)
                tok = (qs.get("t") or qs.get("token") or qs.get("id") or [""])[0].strip()
                if not act:
                    act = (qs.get("a") or qs.get("type") or [""])[0].strip()
            except Exception:
                pass
        elif clean_raw.startswith("{"):
            try:
                obj = json.loads(clean_raw)
                tok = str(obj.get("badgeToken") or obj.get("token") or obj.get("id") or "").strip()
                if not act:
                    act = str(obj.get("type") or "").strip()
            except Exception:
                pass
        else:
            tok = clean_raw
    return tok, act


def _nfc_tap_html(ok: bool, title: str, subtitle: str, detail: str = "") -> str:
    accent = "#3FB950" if ok else "#F85149"
    icon = "🪪" if ok else "⛔"
    redirect_js = (
        '<script>setTimeout(function(){ window.location.replace("/"); }, 950);</script>'
        if ok
        else '<script>setTimeout(function(){ window.location.replace("/login"); }, 2600);</script>'
    )
    return f"""<!DOCTYPE html>
<html lang="nl">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>MycoLab NFC Toegang</title>
    <style>
        body {{
            margin: 0; min-height: 100vh; display: flex; align-items: center; justify-content: center;
            background: radial-gradient(circle at top, #101b29 0%, #070a0f 70%);
            color: #f0f6fc; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
            padding: 16px; box-sizing: border-box;
        }}
        .card {{
            width: 100%; max-width: 400px; background: rgba(21, 26, 34, 0.96);
            border: 1px solid {accent}; border-radius: 16px; padding: 24px;
            text-align: center; box-shadow: 0 20px 50px rgba(0,0,0,0.65);
        }}
        .icon {{ font-size: 46px; margin-bottom: 10px; }}
        h1 {{ margin: 0 0 8px 0; font-size: 19px; font-weight: 800; color: {accent}; }}
        p {{ margin: 0 0 10px 0; font-size: 13px; color: #c9d1d9; line-height: 1.45; }}
        .detail {{ font-size: 11.5px; color: #8b949e; margin-top: 8px; }}
        .btn {{
            display: inline-block; margin-top: 14px; padding: 10px 18px; border-radius: 9px;
            background: #2563eb; color: #fff; text-decoration: none; font-size: 13px; font-weight: 700;
        }}
    </style>
    {redirect_js}
</head>
<body>
    <div class="card">
        <div class="icon">{icon}</div>
        <h1>{title}</h1>
        <p>{subtitle}</p>
        {f'<div class="detail">{detail}</div>' if detail else ''}
        <a class="btn" href="{'/' if ok else '/login'}">{'Open Cleanroom Cockpit' if ok else 'Naar Login'}</a>
    </div>
</body>
</html>"""


def register_auth_middleware_and_routes(app, storage_dir: str, hub_ctx: Optional[Dict[str, Any]] = None):
    ensure_auth_config(storage_dir)

    PUBLIC_EXACT = {
        "/login",
        "/nfc/tap",
        "/api/auth/login",
        "/api/auth/logout",
        "/api/auth/status",
        "/api/auth/nfc_poll",
        "/api/auth/nfc_claim",
        "/api/auth/nfc_web_tap",
        "/api/auth/nfc_status",
        "/static/cleanroom.css",
    }

    WEB_ONLY_PREFIXES = (
        "/api/live_data",
        "/api/kiosk_settings",
        "/api/livekit_room",
        "/api/boost",
        "/api/climate_history",
        "/api/maintenance",
        "/api/lab_notes",
        "/api/auth/",
        "/static/",
    )
    WEB_ONLY_EXACT = {
        "/",
        "/kiosk",
        "/camera/snapshot",
    }

    @app.middleware("http")
    async def cleanroom_auth_middleware(request: Request, call_next):
        path = request.url.path or "/"

        if path in PUBLIC_EXACT:
            return await call_next(request)

        session_tok = request.cookies.get(SESSION_COOKIE_NAME)
        if verify_session_token(storage_dir, session_tok):
            return await call_next(request)

        is_web_only = (path in WEB_ONLY_EXACT) or any(path.startswith(p) for p in WEB_ONLY_PREFIXES)
        if not is_web_only and is_native_ios_client(request):
            return await call_next(request)

        accept = (request.headers.get("accept") or "").lower()
        if "text/html" in accept or path in {"/", "/kiosk"}:
            next_q = quote(path if path != "/" else "/", safe="/")
            return RedirectResponse(url=f"/login?next={next_q}", status_code=302)

        return JSONResponse(
            status_code=401,
            content={"success": False, "detail": "Authenticatie vereist. Log eerst in via /login."},
        )

    @app.get("/login", response_class=HTMLResponse)
    def login_page(request: Request, next: str = "/"):
        if verify_session_token(storage_dir, request.cookies.get(SESSION_COOKIE_NAME)):
            return RedirectResponse(url=_safe_next_url(next), status_code=302)
        login_html = os.path.join(STATIC_DIR, "cleanroom_login.html")
        if os.path.exists(login_html):
            with open(login_html, "r", encoding="utf-8") as f:
                return HTMLResponse(content=f.read())
        return HTMLResponse(content="<h1>Login pagina ontbreekt</h1>", status_code=500)

    @app.get("/api/auth/status")
    def auth_status(request: Request):
        authed = verify_session_token(storage_dir, request.cookies.get(SESSION_COOKIE_NAME))
        return JSONResponse(content={"authenticated": authed})

    @app.get("/api/auth/nfc_status")
    def auth_nfc_status(request: Request):
        ip = _client_ip(request)
        if not _is_local_network_ip(ip):
            return JSONResponse(status_code=403, content={"success": False})
        badges = _load_nfc_badges(storage_dir)
        return JSONResponse(content={
            "success": True,
            "lan_ip": _get_lan_ip(),
            "badge_count": len(badges),
            "last_scan": get_last_nfc_scan(),
        })

    @app.post("/api/auth/login")
    def auth_login(request: Request, payload: Dict[str, Any] = Body(...)):
        ip = _client_ip(request)
        wait_sec = _check_rate_limit(ip)
        if wait_sec:
            return JSONResponse(
                status_code=429,
                content={"success": False, "error": f"Te veel pogingen. Probeer over {wait_sec}s opnieuw."},
            )

        password = str(payload.get("password") or "")
        remember = bool(payload.get("remember", True))
        if not verify_password(storage_dir, password):
            _record_failed_attempt(ip)
            return JSONResponse(
                status_code=401,
                content={"success": False, "error": "Onjuist wachtwoord."},
            )

        _clear_failed_attempts(ip)
        ttl = SESSION_TTL_SEC if remember else (12 * 3600)
        tok = create_session_token(storage_dir, ttl_sec=ttl)
        resp = JSONResponse(content={"success": True, "next": _safe_next_url(payload.get("next"))})
        resp.set_cookie(
            key=SESSION_COOKIE_NAME,
            value=tok,
            max_age=ttl if remember else None,
            httponly=True,
            samesite="lax",
            path="/",
        )
        return resp

    @app.post("/api/auth/logout")
    def auth_logout():
        resp = JSONResponse(content={"success": True})
        resp.delete_cookie(key=SESSION_COOKIE_NAME, path="/")
        return resp

    @app.post("/api/auth/change_password")
    def auth_change_password(request: Request, payload: Dict[str, Any] = Body(...)):
        if not verify_session_token(storage_dir, request.cookies.get(SESSION_COOKIE_NAME)):
            return JSONResponse(status_code=401, content={"success": False, "error": "Niet ingelogd."})

        current_pw = str(payload.get("current_password") or "")
        new_pw = str(payload.get("new_password") or "").strip()

        if not verify_password(storage_dir, current_pw):
            return JSONResponse(status_code=403, content={"success": False, "error": "Huidig wachtwoord klopt niet."})
        if len(new_pw) < 6:
            return JSONResponse(status_code=400, content={"success": False, "error": "Nieuw wachtwoord moet minimaal 6 tekens zijn."})

        update_password(storage_dir, new_pw)
        tok = create_session_token(storage_dir, ttl_sec=SESSION_TTL_SEC)
        resp = JSONResponse(content={"success": True, "message": "Wachtwoord bijgewerkt. Alle andere apparaten zijn uitgelogd."})
        resp.set_cookie(
            key=SESSION_COOKIE_NAME,
            value=tok,
            max_age=SESSION_TTL_SEC,
            httponly=True,
            samesite="lax",
            path="/",
        )
        return resp

    # MARK: - NFC Tap & Android WallPanel Access Coupling
    def _process_valid_nfc_badge(badge: Dict[str, Any], action_override: str, source: str) -> Dict[str, Any]:
        op_name = str(badge.get("operator_name") or "Operator")
        op_role = str(badge.get("operator_role") or "Mycoloog")
        b_type = (action_override or badge.get("type") or "badge").strip()
        summary = _execute_nfc_hardware_action(b_type, op_name, hub_ctx)
        scan_info = _record_nfc_scan_and_grant(op_name, op_role, b_type, summary, source=source)

        # Update last_used_at in badge registry
        badges = _load_nfc_badges(storage_dir)
        tok = badge.get("token")
        if tok and tok in badges:
            badges[tok]["last_used_at"] = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
            badges[tok]["use_count"] = int(badges[tok].get("use_count", 0)) + 1
            _save_nfc_badges(storage_dir, badges)

        print(f"🪪 [Pi NFC] Pas herkend ({source}): {op_name} ({op_role}) -> {summary}")
        return scan_info

    @app.get("/nfc/tap", response_class=HTMLResponse)
    def nfc_tap_get(request: Request, t: str = "", a: str = ""):
        ip = _client_ip(request)
        wait_sec = _check_rate_limit(ip)
        if wait_sec:
            return HTMLResponse(
                status_code=429,
                content=_nfc_tap_html(False, "Even geduld", f"Te veel mislukte pogingen. Probeer over {wait_sec}s opnieuw."),
            )

        tok, act = _extract_token_and_action("", explicit_token=t, explicit_action=a)
        badges = _load_nfc_badges(storage_dir)
        badge = badges.get(tok) if tok else None

        if not badge:
            _record_failed_attempt(ip)
            return HTMLResponse(
                status_code=403,
                content=_nfc_tap_html(
                    False,
                    "NFC Pas Niet Herkend",
                    "Deze NFC-tag is nog niet gekoppeld aan je Raspberry Pi Hub.",
                    "Programmeer of registreer deze pas eerst in de MycoLab iPhone-app (Tools -> NFC Studio).",
                ),
            )

        _clear_failed_attempts(ip)
        scan_info = _process_valid_nfc_badge(badge, act, source="Android / Browser NFC")
        session_tok = create_session_token(storage_dir, ttl_sec=SESSION_TTL_SEC)
        resp = HTMLResponse(
            content=_nfc_tap_html(
                True,
                f"Welkom, {scan_info['operator_name']}",
                scan_info["action_summary"],
                f"Rol: {scan_info['operator_role']} • Cleanroom scherm ontgrendeld",
            )
        )
        resp.set_cookie(
            key=SESSION_COOKIE_NAME,
            value=session_tok,
            max_age=SESSION_TTL_SEC,
            httponly=True,
            samesite="lax",
            path="/",
        )
        return resp

    @app.post("/api/auth/nfc_web_tap")
    def nfc_web_tap(request: Request, payload: Dict[str, Any] = Body(...)):
        ip = _client_ip(request)
        wait_sec = _check_rate_limit(ip)
        if wait_sec:
            return JSONResponse(status_code=429, content={"success": False, "error": f"Te veel pogingen ({wait_sec}s)."})

        tok, act = _extract_token_and_action(
            str(payload.get("raw") or ""),
            explicit_token=str(payload.get("token") or ""),
            explicit_action=str(payload.get("action") or ""),
        )
        badges = _load_nfc_badges(storage_dir)
        badge = badges.get(tok) if tok else None
        if not badge:
            _record_failed_attempt(ip)
            return JSONResponse(
                status_code=403,
                content={"success": False, "error": "Onbekende NFC-pas. Programmeer hem eerst via de MycoLab iPhone app."},
            )

        _clear_failed_attempts(ip)
        scan_info = _process_valid_nfc_badge(badge, act, source="Android Web NFC")
        session_tok = create_session_token(storage_dir, ttl_sec=SESSION_TTL_SEC)
        resp = JSONResponse(content={"success": True, "scan": scan_info, "next": "/"})
        resp.set_cookie(
            key=SESSION_COOKIE_NAME,
            value=session_tok,
            max_age=SESSION_TTL_SEC,
            httponly=True,
            samesite="lax",
            path="/",
        )
        return resp

    @app.get("/api/auth/nfc_poll")
    def nfc_poll(request: Request):
        ip = _client_ip(request)
        if not _is_local_network_ip(ip):
            return JSONResponse(status_code=403, content={"pending": False})
        with _NFC_LOCK:
            g = _PENDING_NFC_GRANT
            if not g or g.get("claimed") or time.time() > float(g.get("expires_at", 0)):
                return JSONResponse(content={"pending": False})
            return JSONResponse(content={
                "pending": True,
                "claim_id": g["claim_id"],
                "operator_name": g["operator_name"],
                "operator_role": g["operator_role"],
                "action_summary": g["action_summary"],
            })

    @app.post("/api/auth/nfc_claim")
    def nfc_claim(request: Request, payload: Dict[str, Any] = Body(...)):
        global _PENDING_NFC_GRANT
        ip = _client_ip(request)
        if not _is_local_network_ip(ip):
            return JSONResponse(status_code=403, content={"success": False, "error": "Alleen op lokaal lab-netwerk toegestaan."})

        claim_id = str(payload.get("claim_id") or "").strip()
        with _NFC_LOCK:
            g = _PENDING_NFC_GRANT
            if not g or g.get("claimed") or time.time() > float(g.get("expires_at", 0)):
                return JSONResponse(status_code=404, content={"success": False, "error": "Geen actieve NFC-ontgrendeling."})
            if not hmac.compare_digest(claim_id, str(g.get("claim_id") or "")):
                return JSONResponse(status_code=403, content={"success": False, "error": "Ongeldige claim token."})
            g["claimed"] = True

        session_tok = create_session_token(storage_dir, ttl_sec=SESSION_TTL_SEC)
        resp = JSONResponse(content={"success": True, "operator_name": g["operator_name"], "next": "/"})
        resp.set_cookie(
            key=SESSION_COOKIE_NAME,
            value=session_tok,
            max_age=SESSION_TTL_SEC,
            httponly=True,
            samesite="lax",
            path="/",
        )
        return resp

    @app.get("/api/app/web_auth_info")
    def app_web_auth_info(request: Request):
        if not (verify_session_token(storage_dir, request.cookies.get(SESSION_COOKIE_NAME)) or is_native_ios_client(request)):
            return JSONResponse(status_code=401, content={"success": False, "error": "Authenticatie vereist."})
        cfg = ensure_auth_config(storage_dir)
        return JSONResponse(content={
            "success": True,
            "has_password": bool(cfg.get("password_hash")),
            "token_version": int(cfg.get("token_version", 1)),
            "updated_at": cfg.get("updated_at", ""),
            "lan_ip": _get_lan_ip(),
        })

    @app.post("/api/app/sync_web_password")
    def app_sync_web_password(request: Request, payload: Dict[str, Any] = Body(...)):
        if not (verify_session_token(storage_dir, request.cookies.get(SESSION_COOKIE_NAME)) or is_native_ios_client(request)):
            return JSONResponse(status_code=401, content={"success": False, "error": "Authenticatie vereist."})
        pw = str(payload.get("password") or "").strip()
        ts = float(payload.get("updated_at") or 0.0)
        res = sync_password_from_app(storage_dir, pw, updated_ts=ts)
        status = 200 if res.get("success") else 400
        return JSONResponse(status_code=status, content=res)

    @app.get("/api/app/nfc_badges")
    def app_list_nfc_badges(request: Request):
        if not (verify_session_token(storage_dir, request.cookies.get(SESSION_COOKIE_NAME)) or is_native_ios_client(request)):
            return JSONResponse(status_code=401, content={"success": False, "error": "Authenticatie vereist."})
        badges = _load_nfc_badges(storage_dir)
        return JSONResponse(content={
            "success": True,
            "lan_ip": _get_lan_ip(),
            "count": len(badges),
            "badges": list(badges.values()),
        })

    @app.post("/api/app/nfc_register")
    def app_register_nfc_badge(request: Request, payload: Dict[str, Any] = Body(...)):
        if not (verify_session_token(storage_dir, request.cookies.get(SESSION_COOKIE_NAME)) or is_native_ios_client(request)):
            return JSONResponse(status_code=401, content={"success": False, "error": "Authenticatie vereist."})

        tok = str(payload.get("token") or payload.get("badge_token") or "").strip()
        if len(tok) < 8:
            return JSONResponse(status_code=400, content={"success": False, "error": "Ongeldig badge token (min 8 tekens)."})

        badges = _load_nfc_badges(storage_dir)
        existing = badges.get(tok, {})
        badges[tok] = {
            "token": tok,
            "badge_id": str(payload.get("badge_id") or existing.get("badge_id") or tok),
            "type": str(payload.get("type") or existing.get("type") or "badge"),
            "operator_name": str(payload.get("operator_name") or existing.get("operator_name") or "Jorit"),
            "operator_role": str(payload.get("operator_role") or existing.get("operator_role") or "Hoofd Mycoloog"),
            "batch_id": payload.get("batch_id") or existing.get("batch_id"),
            "created_at": existing.get("created_at") or datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
            "updated_at": datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
            "use_count": int(existing.get("use_count", 0)),
        }
        _save_nfc_badges(storage_dir, badges)
        print(f"🪪 [Pi NFC] Badge geregistreerd: {badges[tok]['operator_name']} ({badges[tok]['type']})")
        return JSONResponse(content={
            "success": True,
            "lan_ip": _get_lan_ip(),
            "badge": badges[tok],
            "total_badges": len(badges),
        })

    @app.post("/api/app/nfc_delete")
    def app_delete_nfc_badge(request: Request, payload: Dict[str, Any] = Body(...)):
        if not (verify_session_token(storage_dir, request.cookies.get(SESSION_COOKIE_NAME)) or is_native_ios_client(request)):
            return JSONResponse(status_code=401, content={"success": False, "error": "Authenticatie vereist."})
        tok = str(payload.get("token") or "").strip()
        badges = _load_nfc_badges(storage_dir)
        removed = badges.pop(tok, None) is not None
        if removed:
            _save_nfc_badges(storage_dir, badges)
        return JSONResponse(content={"success": True, "removed": removed, "total_badges": len(badges)})

    @app.post("/api/app/nfc_unlock_kiosk")
    def app_nfc_unlock_kiosk(request: Request, payload: Dict[str, Any] = Body(...)):
        if not (verify_session_token(storage_dir, request.cookies.get(SESSION_COOKIE_NAME)) or is_native_ios_client(request)):
            return JSONResponse(status_code=401, content={"success": False, "error": "Authenticatie vereist."})
        op_name = str(payload.get("operator_name") or "Jorit")
        op_role = str(payload.get("operator_role") or "Hoofd Mycoloog")
        scan_info = _record_nfc_scan_and_grant(
            op_name,
            op_role,
            "badge",
            "Ontgrendeld via iPhone NFC HUD",
            source="iPhone NFC Pas",
        )
        return JSONResponse(content={"success": True, "scan": scan_info})
