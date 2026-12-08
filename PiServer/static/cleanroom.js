var SETTINGS = {
    sleep_timeout_sec: 120,
    sleep_show_clock: true,
    night_dim_mode: 'auto',
    night_start_hour: 21,
    night_end_hour: 7,
    brightness_pct: 100,
    fae_boost_sec: 180,
    mist_boost_sec: 60,
    alert_sound_enabled: false,
    livekit_auto_connect: true,
    livekit_quality: 'medium',
    maintenance_minutes: 15,
    cam_rotation: 0,
    cam_fit: 'cover'
};
var bottomChartMetric = 'vpd';
var lastHistoryData = null;

var cachedData = null;
var batchFilter = 'all';
var lastActivityMs = Date.now();
var isSleeping = false;
var lastSeenNfcTs = 0;

function showNfcBanner(scan) {
    if (!scan) return;
    resetActivity();
    var el = document.getElementById('nfc-live-toast');
    if (!el) {
        el = document.createElement('div');
        el.id = 'nfc-live-toast';
        el.style.position = 'fixed';
        el.style.top = '10px';
        el.style.left = '50%';
        el.style.transform = 'translateX(-50%)';
        el.style.zIndex = '9999';
        el.style.background = 'rgba(13, 25, 38, 0.96)';
        el.style.border = '1px solid #38bdf8';
        el.style.borderRadius = '999px';
        el.style.padding = '7px 16px';
        el.style.color = '#e0f2fe';
        el.style.fontSize = '12px';
        el.style.fontWeight = '700';
        el.style.boxShadow = '0 8px 24px rgba(0,0,0,0.55)';
        el.style.display = 'none';
        document.body.appendChild(el);
    }
    var op = scan.operator_name || 'Operator';
    var msg = scan.message || scan.action_summary || 'NFC Pas Gescand';
    el.innerText = '\ud83e\udeaa ' + op + ' \u2022 ' + msg;
    el.style.display = 'block';
    if (el._hideTimer) clearTimeout(el._hideTimer);
    el._hideTimer = setTimeout(function() {
        el.style.display = 'none';
    }, 4500);
}

function redirectToLogin() {
    pauseLiveKitForSleep();
    var nextPath = encodeURIComponent(window.location.pathname || '/');
    window.location.replace('/login?next=' + nextPath);
}

function apiFetch(url, options) {
    return fetch(url, options).then(function(res) {
        if (res.status === 401) {
            redirectToLogin();
            throw new Error('Unauthorized');
        }
        return res;
    });
}
var lkRoom = null;
var lkConnectedRoomName = null;
var lkConnecting = false;
var activeVideoEl = null;
var activeVideoPub = null;
var lkAvailableRooms = [];
var lkPreferredRoom = null;
var camList = [];
var activeCamId = '';
var activeCamLabel = 'Cam';
var camTorchOn = false;
var lastBeepMs = 0;
var tlLoadedOnce = false;

function pad2(n) {
    return n < 10 ? '0' + n : '' + n;
}

function fmtDuration(sec) {
    if (sec === null || sec === undefined || sec < 0) return '--';
    sec = Math.floor(sec);
    var h = Math.floor(sec / 3600);
    var m = Math.floor((sec % 3600) / 60);
    var s = sec % 60;
    if (h > 0) return h + 'u ' + pad2(m) + 'm';
    return pad2(m) + ':' + pad2(s);
}

/* ---------------- Swipe & Navigation ---------------- */
var historyHours = 24;
var historyLoadedOnce = false;
var labLoadedOnce = false;
var fsZoomScale = 1;

function onPageActivated(idx) {
    if (idx === 1 && !historyLoadedOnce) {
        loadClimateHistory();
        historyLoadedOnce = true;
    } else if (idx === 1) {
        loadClimateHistory();
    }
    if (idx === 3 && !tlLoadedOnce) {
        loadTimelapseList();
        tlLoadedOnce = true;
    }
    if (idx === 4 && !labLoadedOnce) {
        loadLabNotes();
        labLoadedOnce = true;
    }
}

function goToPage(idx) {
    var scroller = document.getElementById('pages-scroller');
    if (!scroller) return;
    scroller.scrollTo({ left: idx * scroller.clientWidth, behavior: 'smooth' });
    updateNavPills(idx);
    onPageActivated(idx);
}

function updateNavPills(activeIdx) {
    var pills = document.querySelectorAll('#nav-tabs .nav-pill');
    for (var i = 0; i < pills.length; i++) {
        var pIdx = parseInt(pills[i].getAttribute('data-page'), 10);
        if (pIdx === activeIdx) pills[i].classList.add('active');
        else pills[i].classList.remove('active');
    }
}

function initSwipeListener() {
    var scroller = document.getElementById('pages-scroller');
    if (!scroller) return;
    var scrollTimer = null;
    scroller.addEventListener('scroll', function() {
        clearTimeout(scrollTimer);
        scrollTimer = setTimeout(function() {
            var w = scroller.clientWidth || 1;
            var idx = Math.round(scroller.scrollLeft / w);
            updateNavPills(idx);
            onPageActivated(idx);
        }, 70);
    }, { passive: true });
}

/* ---------------- Auto-Sleep & Visual Modes ---------------- */
function resetActivity() {
    lastActivityMs = Date.now();
}

function pauseLiveKitForSleep() {
    lkConnecting = false;
    if (lkRoom) {
        try { lkRoom.disconnect(); } catch (e) {}
        lkRoom = null;
    }
    lkConnectedRoomName = null;
    activeVideoEl = null;
    activeVideoPub = null;
    var w1 = document.getElementById('lk-video-wrap');
    var w2 = document.getElementById('lk-fs-wrap');
    if (w1) w1.innerHTML = '';
    if (w2) w2.innerHTML = '';
    setCamBadge('SLAAPSTAND', false);
}

function enterSleep() {
    if (isSleeping) return;
    isSleeping = true;
    pauseLiveKitForSleep();
    var el = document.getElementById('amoled-sleep');
    var cw = document.getElementById('sleep-clock-wrap');
    if (cw) cw.style.display = SETTINGS.sleep_show_clock ? 'block' : 'none';
    if (el) el.style.display = 'flex';
    updateClocks();
}

function wakeFromSleep(evt) {
    if (evt && typeof evt.stopPropagation === 'function') evt.stopPropagation();
    if (!isSleeping) return;
    isSleeping = false;
    lastActivityMs = Date.now();
    var el = document.getElementById('amoled-sleep');
    if (el) el.style.display = 'none';
    fetchLiveData();
    reconnectLiveKit(true);
    refreshFallbackSnapshot();
}

function updateClocks() {
    var now = new Date();
    var str = pad2(now.getHours()) + ':' + pad2(now.getMinutes());
    var tc = document.getElementById('top-clock');
    var sc = document.getElementById('sleep-time');
    if (tc) tc.innerText = str;
    if (sc) sc.innerText = str;
}

function applyVisualSettings() {
    var hr = new Date().getHours();
    var isNight = hr >= (SETTINGS.night_start_hour || 21) || hr < (SETTINGS.night_end_hour || 7);
    var useRed = SETTINGS.night_dim_mode === 'on' || (SETTINGS.night_dim_mode === 'auto' && isNight);
    if (useRed) document.body.classList.add('red-night-mode');
    else document.body.classList.remove('red-night-mode');

    var ov = document.getElementById('brightness-overlay');
    if (ov) {
        var b = Number(SETTINGS.brightness_pct || 100);
        ov.style.opacity = String(Math.max(0, Math.min(0.75, ((100 - b) / 100) * 0.78)));
    }

    // Update boost button labels when not actively boosting
    updateBoostButtonsUI();
    highlightSettingsButtons();
}

function setNightHours(startH, endH) {
    updateSetting('night_start_hour', startH);
    updateSetting('night_end_hour', endH);
}

function rotateCameraStream() {
    var cur = parseInt(SETTINGS.cam_rotation || 0, 10);
    var next = (cur + 90) % 360;
    updateSetting('cam_rotation', next);
    applyStreamRotationAndFit();
}

function toggleCamFit() {
    var cur = SETTINGS.cam_fit || 'cover';
    var next = (cur === 'cover') ? 'contain' : 'cover';
    updateSetting('cam_fit', next);
    applyStreamRotationAndFit();
}

function applyStreamRotationAndFit() {
    var rot = parseInt(SETTINGS.cam_rotation || 0, 10) % 360;
    var fit = SETTINGS.cam_fit || 'cover';
    var fsOpen = document.getElementById('cam-fullscreen-modal').style.display === 'flex';
    var zoom = fsOpen ? (fsZoomScale || 1) : 1;

    var rotLbl = document.getElementById('cam-rot-lbl');
    var fsRotLbl = document.getElementById('fs-rot-lbl');
    var fsFitLbl = document.getElementById('fs-fit-lbl');
    if (rotLbl) rotLbl.innerText = rot + '°';
    if (fsRotLbl) fsRotLbl.innerText = rot + '°';
    if (fsFitLbl) fsFitLbl.innerText = (fit === 'cover') ? 'Vul' : 'Pass';

    var stages = [
        { box: document.querySelector('.cam-preview-box'), wrap: document.getElementById('lk-video-wrap'), img: document.getElementById('kweekcam-feed') },
        { box: document.getElementById('fs-video-stage'), wrap: document.getElementById('lk-fs-wrap'), img: document.getElementById('kweekcam-fs-feed') }
    ];
    for (var i = 0; i < stages.length; i++) {
        var st = stages[i];
        if (!st.box) continue;
        var cw = st.box.clientWidth || 0;
        var ch = st.box.clientHeight || 0;
        var elems = [];
        if (st.wrap) {
            var vids = st.wrap.getElementsByTagName('video');
            for (var v = 0; v < vids.length; v++) elems.push(vids[v]);
        }
        if (st.img) elems.push(st.img);

        for (var e = 0; e < elems.length; e++) {
            var el = elems[e];
            el.style.objectFit = fit;
            if ((rot === 90 || rot === 270) && cw > 0 && ch > 0) {
                el.style.position = 'absolute';
                el.style.left = '50%';
                el.style.top = '50%';
                el.style.width = ch + 'px';
                el.style.height = cw + 'px';
                el.style.maxWidth = 'none';
                el.style.maxHeight = 'none';
                el.style.transform = 'translate(-50%, -50%) rotate(' + rot + 'deg) scale(' + zoom + ')';
            } else {
                el.style.position = 'absolute';
                el.style.left = '50%';
                el.style.top = '50%';
                el.style.width = '100%';
                el.style.height = '100%';
                el.style.maxWidth = '100%';
                el.style.maxHeight = '100%';
                el.style.transform = 'translate(-50%, -50%) rotate(' + rot + 'deg) scale(' + zoom + ')';
            }
        }
    }
}

function highlightSettingsButtons() {
    var nightSpan = String(SETTINGS.night_start_hour || 21) + '-' + String(SETTINGS.night_end_hour || 7);
    var map = {
        'seg-sleep': String(SETTINGS.sleep_timeout_sec),
        'seg-clock': String(SETTINGS.sleep_show_clock),
        'seg-night': String(SETTINGS.night_dim_mode),
        'seg-night-hrs': nightSpan,
        'seg-bright': String(SETTINGS.brightness_pct),
        'seg-rot': String(SETTINGS.cam_rotation || 0),
        'seg-fit': String(SETTINGS.cam_fit || 'cover'),
        'seg-qual': String(SETTINGS.livekit_quality),
        'seg-lkauto': String(SETTINGS.livekit_auto_connect !== false),
        'seg-fae': String(SETTINGS.fae_boost_sec),
        'seg-mist': String(SETTINGS.mist_boost_sec),
        'seg-maint': String(SETTINGS.maintenance_minutes || 15),
        'seg-sound': String(SETTINGS.alert_sound_enabled)
    };
    Object.keys(map).forEach(function(groupId) {
        var grp = document.getElementById(groupId);
        if (!grp) return;
        var btns = grp.querySelectorAll('.seg-btn');
        for (var i = 0; i < btns.length; i++) {
            var v = btns[i].getAttribute('data-val');
            if (v !== null && v === map[groupId]) btns[i].classList.add('active');
            else btns[i].classList.remove('active');
        }
    });
}

function loadSettings() {
    apiFetch('/api/kiosk_settings')
        .then(function(r) { return r.json(); })
        .then(function(cfg) {
            if (cfg && typeof cfg === 'object') {
                Object.keys(cfg).forEach(function(k) { SETTINGS[k] = cfg[k]; });
                applyVisualSettings();
            }
        })
        .catch(function() {});
}

function updateSetting(key, val) {
    SETTINGS[key] = val;
    applyVisualSettings();
    if (key === 'livekit_quality' && activeVideoPub) {
        applyStreamQuality(activeVideoPub);
    }
    if (key === 'cam_rotation' || key === 'cam_fit') {
        applyStreamRotationAndFit();
    }
    if (key === 'livekit_auto_connect' && val) {
        reconnectLiveKit(true);
    }
    var payload = {};
    payload[key] = val;
    apiFetch('/api/kiosk_settings', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(payload)
    }).then(function() {
        var msg = document.getElementById('settings-saved-msg');
        if (msg) {
            msg.style.opacity = '1';
            setTimeout(function() { msg.style.opacity = '0'; }, 1600);
        }
    }).catch(function() {});
}

function playAlertBeep() {
    try {
        var AudioCtx = window.AudioContext || window.webkitAudioContext;
        if (!AudioCtx) return;
        var ctx = new AudioCtx();
        var osc = ctx.createOscillator();
        var gain = ctx.createGain();
        osc.type = 'sine';
        osc.frequency.setValueAtTime(660, ctx.currentTime);
        gain.gain.setValueAtTime(0.08, ctx.currentTime);
        gain.gain.exponentialRampToValueAtTime(0.001, ctx.currentTime + 0.35);
        osc.connect(gain);
        gain.connect(ctx.destination);
        osc.start();
        osc.stop(ctx.currentTime + 0.35);
    } catch (e) {}
}

/* ---------------- Devices & Boosts ---------------- */
function toggleDevice(id, name, devType, targetState) {
    apiFetch('/switch', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
            device_id: id,
            name: name,
            device_type: devType,
            on: targetState,
            trigger: 'WallPanel Cleanroom'
        })
    }).then(function() { fetchLiveData(); });
}

function triggerBoost(devType) {
    var dur = devType === 'ExhaustFan' ? (SETTINGS.fae_boost_sec || 180) : (SETTINGS.mist_boost_sec || 60);
    var isCurrentlyBoosting = false;
    if (cachedData && cachedData.devices) {
        for (var i = 0; i < cachedData.devices.length; i++) {
            if (cachedData.devices[i].type === devType && cachedData.devices[i].is_boosting) {
                isCurrentlyBoosting = true;
            }
        }
    }
    apiFetch('/api/boost', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ device_type: devType, duration_sec: dur, cancel: isCurrentlyBoosting })
    }).then(function() { fetchLiveData(); });
}

function updateBoostButtonsUI() {
    var fanBtn = document.getElementById('btn-boost-fan');
    var fanLbl = document.getElementById('lbl-boost-fan');
    var mistBtn = document.getElementById('btn-boost-mist');
    var mistLbl = document.getElementById('lbl-boost-mist');
    var fanSec = SETTINGS.fae_boost_sec || 180;
    var mistSec = SETTINGS.mist_boost_sec || 60;

    var fanBoostRem = null;
    var mistBoostRem = null;
    if (cachedData && cachedData.devices) {
        cachedData.devices.forEach(function(d) {
            if (d.type === 'ExhaustFan' && d.is_boosting && d.remaining_on_sec !== null) fanBoostRem = d.remaining_on_sec;
            if (d.type === 'Humidifier' && d.is_boosting && d.remaining_on_sec !== null) mistBoostRem = d.remaining_on_sec;
        });
    }

    if (fanBtn && fanLbl) {
        if (fanBoostRem !== null) {
            fanBtn.classList.add('boosting');
            fanLbl.innerText = 'FAE Stop (' + fmtDuration(fanBoostRem) + ')';
        } else {
            fanBtn.classList.remove('boosting');
            fanLbl.innerText = 'FAE Boost (' + Math.round(fanSec / 60) + 'm)';
        }
    }
    if (mistBtn && mistLbl) {
        if (mistBoostRem !== null) {
            mistBtn.classList.add('boosting');
            mistLbl.innerText = 'Mist Stop (' + fmtDuration(mistBoostRem) + ')';
        } else {
            mistBtn.classList.remove('boosting');
            mistLbl.innerText = 'Mist (' + (mistSec >= 120 ? Math.round(mistSec / 60) + 'm' : mistSec + 's') + ')';
        }
    }

    var mBtn = document.getElementById('btn-maint');
    var mIco = document.getElementById('ico-maint');
    var mLbl = document.getElementById('lbl-maint');
    if (mBtn && mLbl && cachedData) {
        if (cachedData.maintenance_mode) {
            mBtn.classList.add('maint-on');
            if (mIco) mIco.innerText = '⏸️';
            var mRem = cachedData.maintenance_remaining_sec || 0;
            mLbl.innerText = mRem > 0 ? ('Hervat (' + fmtDuration(mRem) + ')') : 'Hervat';
        } else {
            mBtn.classList.remove('maint-on');
            if (mIco) mIco.innerText = '🧰';
            mLbl.innerText = 'Onderhoud';
        }
    }
}

function toggleMaintenance() {
    var cur = cachedData && cachedData.maintenance_mode;
    apiFetch('/api/maintenance', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ active: !cur, minutes: parseInt(SETTINGS.maintenance_minutes || 15, 10) })
    }).then(function() { fetchLiveData(); });
}

/* ---------------- Data Fetch & 1s Countdown Tick ---------------- */
function fetchLiveData() {
    apiFetch('/api/live_data')
        .then(function(r) { return r.json(); })
        .then(function(data) {
            cachedData = data;
            renderAllLiveData();
        })
        .catch(function() {});
}

function renderAllLiveData() {
    if (!cachedData) return;
    if (cachedData.last_nfc_scan && (cachedData.last_nfc_scan.timestamp || cachedData.last_nfc_scan.unix_ts)) {
        var nfcTs = Number(cachedData.last_nfc_scan.timestamp || cachedData.last_nfc_scan.unix_ts) || 0;
        var nowSec = Date.now() / 1000;
        if (lastSeenNfcTs === 0) {
            if (nowSec - nfcTs <= 20) {
                showNfcBanner(cachedData.last_nfc_scan);
            }
            lastSeenNfcTs = nfcTs;
        } else if (nfcTs > lastSeenNfcTs) {
            lastSeenNfcTs = nfcTs;
            showNfcBanner(cachedData.last_nfc_scan);
        }
    }
    var c = cachedData.climate || {};

    // Telemetry
    var tempEl = document.getElementById('val-temp');
    var humEl = document.getElementById('val-hum');
    var vpdEl = document.getElementById('val-vpd');
    var co2El = document.getElementById('val-co2');

    tempEl.innerText = c.has_temp && c.temp !== null ? (c.temp + '°C') : '--.-°C';
    document.getElementById('sync-temp').innerText = c.temp_age || '--';
    document.getElementById('target-temp').innerText = 'Doel: ' + (c.target_temp || 23.5) + '°C';

    humEl.innerText = c.has_hum && c.hum !== null ? (c.hum + '%') : '--.-%';
    document.getElementById('sync-hum').innerText = c.hum_age || '--';
    document.getElementById('target-hum').innerText = 'Doel: ' + (c.target_hum || 90) + '%';

    vpdEl.innerText = c.vpd !== null && c.vpd !== undefined ? (c.vpd + ' kPa') : '-- kPa';
    co2El.innerText = c.co2 !== null && c.co2 !== undefined ? (c.co2 + ' PPM') : '-- PPM';

    var scSub = document.getElementById('sleep-climate');
    if (scSub) {
        var tTxt = c.has_temp && c.temp !== null ? c.temp + '°C' : '--°C';
        var hTxt = c.has_hum && c.hum !== null ? c.hum + '%' : '--%';
        var vTxt = c.vpd !== null && c.vpd !== undefined ? c.vpd + ' kPa' : '-- kPa';
        scSub.innerText = tTxt + '  •  ' + hTxt + ' RV  •  ' + vTxt;
    }

    // Climate Threshold Alerts
    var hasAlert = false;
    var boxTemp = document.getElementById('box-temp');
    var boxHum = document.getElementById('box-hum');
    if (c.has_temp && c.temp !== null && (c.temp > c.max_temp_alert || c.temp < c.min_temp_alert)) {
        if (boxTemp) boxTemp.classList.add('alert-border');
        hasAlert = true;
    } else if (boxTemp) {
        boxTemp.classList.remove('alert-border');
    }
    if (c.has_hum && c.hum !== null && c.hum < c.min_hum_alert) {
        if (boxHum) boxHum.classList.add('alert-border');
        hasAlert = true;
    } else if (boxHum) {
        boxHum.classList.remove('alert-border');
    }
    // Fysieke Optische Camera Sensor Scan uitlezing
    var optTxtEl = document.getElementById('opt-scan-text');
    if (optTxtEl) {
        if (c.last_scan_time) {
            var scanParts = ['Laatste fysieke scan: ' + c.last_scan_time];
            if (c.last_scan_age) scanParts.push('(' + c.last_scan_age + ')');
            if (c.last_scan_temp !== null && c.last_scan_temp !== undefined) scanParts.push(c.last_scan_temp + '°C');
            if (c.last_scan_hum !== null && c.last_scan_hum !== undefined) scanParts.push(c.last_scan_hum + '%');
            optTxtEl.innerText = scanParts.join(' • ');
        } else {
            optTxtEl.innerText = 'Fysieke camera-scan: nog geen meting';
        }
    }

    var piSum = document.getElementById('set-pi-summary');
    if (piSum) {
        piSum.innerText = 'Doel: ' + (c.target_temp || '--') + '°C / ' + (c.target_hum || '--') + '% RV • Fysieke scan: ' + (c.last_scan_time || '--') + (c.last_scan_age ? (' (' + c.last_scan_age + ')') : '');
    }
    var sysSum = document.getElementById('set-sys-summary');
    if (sysSum) {
        var lkState = cachedData.livekit_online ? 'Online' : 'Offline';
        var usbInfo = cachedData.storage_free_gb !== null ? (cachedData.storage_free_gb + ' GB vrij') : 'SD opslag';
        sysSum.innerText = 'LiveKit: ' + lkState + ' • Opslag: ' + usbInfo + ' • Sync: ' + (cachedData.timestamp || '--');
    }
    if (hasAlert && SETTINGS.alert_sound_enabled && (Date.now() - lastBeepMs > 60000)) {
        lastBeepMs = Date.now();
        playAlertBeep();
    }

    // Camera Battery Badge with Unplugged/Low-Battery warning
    var battEl = document.getElementById('cam-batt-badge');
    if (battEl) {
        if (cachedData.camera_battery_pct !== null && cachedData.camera_battery_pct !== undefined) {
            battEl.style.display = 'inline-block';
            battEl.classList.remove('batt-warn');
            battEl.classList.remove('batt-crit');
            if (cachedData.camera_batt_low) {
                battEl.classList.add('batt-crit');
                battEl.innerText = '🪫 ' + cachedData.camera_battery_pct + '%';
            } else if (cachedData.camera_unplugged) {
                battEl.classList.add('batt-warn');
                battEl.innerText = '⚠️🔋 ' + cachedData.camera_battery_pct + '%';
            } else {
                battEl.innerText = '⚡ ' + cachedData.camera_battery_pct + '%';
            }
        } else {
            battEl.style.display = 'none';
        }
    }

    // Autopilot & Logs
    if (cachedData.last_log) document.getElementById('autopilot-log').innerText = cachedData.last_log;
    if (cachedData.timestamp) document.getElementById('sync-time').innerText = cachedData.timestamp;
    var apDot = document.getElementById('ap-dot');
    if (apDot) apDot.style.background = cachedData.autopilot_enabled ? '#3FB950' : '#D29922';

    // Batches
    document.getElementById('batch-count-btn').innerText = cachedData.batch_count || 0;
    renderBatchesList();
    renderPlugsAndTimers();
    renderLogsList();
}

function renderPlugsAndTimers() {
    if (!cachedData) return;
    var devices = cachedData.devices || [];
    var tFan = document.getElementById('t-fan');
    var tMist = document.getElementById('t-mist');

    var plugsHtml = '';
    devices.forEach(function(d) {
        var icon = d.type === 'Light' ? '💡' : (d.type === 'Humidifier' ? '🌫️' : '💨');
        var isOn = d.is_on;
        var stTxt = isOn ? 'AAN' : 'UIT';
        var stBg = isOn ? 'rgba(63,185,80,0.2)' : 'rgba(139,148,158,0.14)';
        var stCol = isOn ? '#3FB950' : '#8B949E';

        var miniTimer = '';
        if (isOn && d.remaining_on_sec !== null && d.remaining_on_sec !== undefined) {
            miniTimer = '⏱ ' + fmtDuration(d.remaining_on_sec);
        } else if (!isOn && d.lock_remaining_sec > 0) {
            miniTimer = '🔒 ' + fmtDuration(d.lock_remaining_sec);
        } else if (!isOn && d.next_cycle_sec !== null && d.next_cycle_sec !== undefined) {
            miniTimer = '⏳ ' + fmtDuration(d.next_cycle_sec);
        }

        var apGlobalOn = cachedData.autopilot_enabled !== false && !cachedData.maintenance_mode;
        var hasHumSensor = cachedData.climate && cachedData.climate.has_hum;

        // Update left Timers Card (Mirrors iOS & Pi Autopilot exactly)
        if (d.type === 'ExhaustFan' && tFan) {
            if (isOn) {
                tFan.className = 't-val active-on';
                tFan.innerText = d.remaining_on_sec !== null ? 'AAN • ' + fmtDuration(d.remaining_on_sec) : 'AAN (Handmatig)';
            } else if (!apGlobalOn || d.auto_control_enabled === false) {
                tFan.className = 't-val';
                tFan.innerText = cachedData.maintenance_mode ? 'Onderhoud' : 'Autopilot UIT';
            } else if (d.lock_remaining_sec > 0) {
                tFan.className = 't-val locked';
                tFan.innerText = 'Nevel-slot • ' + fmtDuration(d.lock_remaining_sec);
            } else if (d.effective_from_sec > 0) {
                tFan.className = 't-val';
                tFan.innerText = 'Start over ' + fmtDuration(d.effective_from_sec);
            } else if (d.starting_soon) {
                tFan.className = 't-val active-on';
                tFan.innerText = 'Start zo...';
            } else {
                tFan.className = 't-val';
                tFan.innerText = d.next_cycle_sec !== null ? 'Over ' + fmtDuration(d.next_cycle_sec) : 'UIT';
            }
        }
        if (d.type === 'Humidifier' && tMist) {
            if (isOn) {
                tMist.className = 't-val active-on';
                tMist.innerText = d.remaining_on_sec !== null ? 'AAN • ' + fmtDuration(d.remaining_on_sec) : 'AAN (Handmatig)';
            } else if (!apGlobalOn || d.auto_control_enabled === false) {
                tMist.className = 't-val';
                tMist.innerText = cachedData.maintenance_mode ? 'Onderhoud' : 'Autopilot UIT';
            } else if (d.effective_from_sec > 0) {
                tMist.className = 't-val';
                tMist.innerText = 'Start over ' + fmtDuration(d.effective_from_sec);
            } else if (d.autopilot_mode === 'auto') {
                tMist.className = 't-val';
                tMist.innerText = hasHumSensor ? 'Sensorgestuurd (RV)' : 'Wacht op sensor';
            } else if (d.starting_soon) {
                tMist.className = 't-val active-on';
                tMist.innerText = 'Start zo...';
            } else {
                tMist.className = 't-val';
                tMist.innerText = d.next_cycle_sec !== null ? 'Over ' + fmtDuration(d.next_cycle_sec) : 'UIT';
            }
        }

        plugsHtml += '<div class="plug-card ' + (isOn ? 'is-on' : '') + '" onclick="toggleDevice(\'' + d.id + '\', \'' + d.name.replace(/'/g, '') + '\', \'' + d.type + '\', ' + (!isOn) + ')">' +
            '<div class="plug-top">' +
                '<span class="plug-icon">' + icon + '</span>' +
                '<span class="plug-badge" style="background:' + stBg + ';color:' + stCol + ';">' + stTxt + '</span>' +
            '</div>' +
            '<div class="plug-name-row">' +
                '<span class="plug-name">' + d.name + '</span>' +
            '</div>' +
        '</div>';
    });
    if (plugsHtml) {
        document.getElementById('plugs-container').innerHTML = plugsHtml;
    }
    updateBoostButtonsUI();
}

function tickCountdowns1s() {
    updateClocks();
    // Auto-sleep check
    if (SETTINGS.sleep_timeout_sec > 0 && !isSleeping) {
        if (Date.now() - lastActivityMs >= SETTINGS.sleep_timeout_sec * 1000) {
            enterSleep();
        }
    }
    // Burn-in drift on sleep clock every ~30s
    if (isSleeping && SETTINGS.sleep_show_clock && (new Date().getSeconds() % 30 === 0)) {
        var cw = document.getElementById('sleep-clock-wrap');
        if (cw) {
            var dx = Math.round((Math.random() - 0.5) * 40);
            var dy = Math.round((Math.random() - 0.5) * 30);
            cw.style.transform = 'translate(' + dx + 'px, ' + dy + 'px)';
        }
    }

    if (!cachedData) return;
    if (cachedData.maintenance_mode && cachedData.maintenance_remaining_sec > 0) {
        cachedData.maintenance_remaining_sec -= 1;
        if (cachedData.maintenance_remaining_sec === 0) fetchLiveData();
    }
    if (!cachedData.devices) return;
    cachedData.devices.forEach(function(d) {
        if (d.remaining_on_sec !== null && d.remaining_on_sec > 0) d.remaining_on_sec -= 1;
        if (d.next_cycle_sec !== null && d.next_cycle_sec > 0) d.next_cycle_sec -= 1;
        if (d.lock_remaining_sec > 0) d.lock_remaining_sec -= 1;
        if (d.effective_from_sec > 0) d.effective_from_sec -= 1;
    });
    renderPlugsAndTimers();
}

/* ---------------- Batches & Logs ---------------- */
function setBatchFilter(f, btn) {
    batchFilter = f;
    var btns = document.querySelectorAll('#batch-filters .filter-pill');
    for (var i = 0; i < btns.length; i++) btns[i].classList.remove('active');
    if (btn) btn.classList.add('active');
    renderBatchesList();
}

function renderBatchesList() {
    var container = document.getElementById('batches-list-content');
    if (!container) return;
    var list = (cachedData && cachedData.batches) ? cachedData.batches : [];
    var filtered = list.filter(function(b) {
        if (batchFilter === 'all') return true;
        var ph = (b.phase || '').toLowerCase();
        if (batchFilter === 'colon') return ph.indexOf('kolon') >= 0 || ph.indexOf('incub') >= 0 || ph.indexOf('spawn') >= 0;
        if (batchFilter === 'fruit') return ph.indexOf('fruct') >= 0 || ph.indexOf('oogst') >= 0 || ph.indexOf('pin') >= 0;
        return true;
    });
    if (filtered.length === 0) {
        container.innerHTML = '<div class="empty-msg">Geen actieve batches gevonden. Voeg er een toe in de MycoLab iOS app.</div>';
        return;
    }
    var html = '';
    filtered.forEach(function(b) {
        var loc = (b.shelfLocation && b.shelfLocation.trim() !== '') ? b.shelfLocation : 'Geen schap/rij';
        var dayBadge = (b.daysActive !== null && b.daysActive !== undefined) ? '<span class="day-badge">Dag ' + b.daysActive + '</span>' : '';
        var skuBadge = (b.skuCode && b.skuCode !== '') ? '<span class="batch-chip">' + b.skuCode + '</span>' : '';
        var pct = Math.max(0, Math.min(100, Math.round(b.colonizationPercent || 0)));
        var subText = (b.recipeName && b.recipeName !== '') ? b.recipeName : (b.substrateName || 'Substraat');
        var metaParts = [b.containerName || 'Bak', subText];
        if (b.drySubstrateWeightGrams) metaParts.push(Math.round(b.drySubstrateWeightGrams) + 'g');
        if (b.spawnToBulkRatio) metaParts.push('Ratio ' + b.spawnToBulkRatio);

        var extraChips = '';
        if (b.parentCultureLabel) extraChips += '<span class="batch-chip">🧬 ' + b.parentCultureLabel + '</span>';
        if (b.startDateStr) extraChips += '<span class="batch-chip">📅 ' + b.startDateStr + '</span>';
        if (b.lastModifiedAge) extraChips += '<span class="batch-chip">↻ ' + b.lastModifiedAge + '</span>';
        if (b.tags && b.tags.length) {
            for (var ti = 0; ti < Math.min(3, b.tags.length); ti++) {
                extraChips += '<span class="batch-chip">#' + b.tags[ti] + '</span>';
            }
        }
        var noteHtml = (b.sterilizationNotes && b.sterilizationNotes.trim() !== '') ? ('<div class="batch-note-txt">📝 ' + b.sterilizationNotes + '</div>') : '';

        html += '<div class="batch-item">' +
            '<div class="batch-left">' +
                '<div class="batch-title">' + b.strainName + ' #' + b.batchNumber + ' ' + dayBadge + ' ' + skuBadge + '</div>' +
                '<div class="batch-location">📍 ' + loc + '</div>' +
                '<div class="batch-meta">' + metaParts.join(' • ') + '</div>' +
                (extraChips ? ('<div class="batch-tags-row">' + extraChips + '</div>') : '') +
                noteHtml +
            '</div>' +
            '<div class="batch-right">' +
                '<span class="batch-phase-tag">' + b.phase + '</span>' +
                '<span style="font-size:9px; font-weight:800; color:#cbd5e1;">' + pct + '%</span>' +
                '<div class="prog-bar"><div class="prog-fill" style="width:' + pct + '%;"></div></div>' +
            '</div>' +
        '</div>';
    });
    container.innerHTML = html;
}

function renderLogsList() {
    var container = document.getElementById('logs-list-content');
    var badge = document.getElementById('sys-health-badge');
    if (badge && cachedData) {
        var usbTxt = cachedData.storage_free_gb !== null ? ('USB: ' + cachedData.storage_free_gb + ' GB vrij') : 'SD opslag';
        var lkTxt = cachedData.livekit_online ? 'LK: Online' : 'LK: Offline';
        badge.innerText = usbTxt + ' • ' + lkTxt;
    }
    if (!container || !cachedData) return;
    var logs = cachedData.logs || [];
    if (logs.length === 0) {
        container.innerHTML = '<div class="empty-msg">Nog geen logboekmeldingen</div>';
        return;
    }
    var html = '';
    logs.forEach(function(l) {
        var rawT = l.time || l.timestamp || '';
        var t = rawT.length >= 19 ? rawT.slice(11, 19) : rawT;
        var msg = l.message || l.action || ((l.device || 'Systeem') + ': ' + (l.trigger || (l.state ? 'AAN' : 'UIT')));
        html += '<div class="log-row"><span class="log-time">' + t + '</span>' + msg + '</div>';
    });
    container.innerHTML = html;
}

/* ---------------- Timelapse Player ---------------- */
function loadTimelapseList() {
    apiFetch('/timelapse/list')
        .then(function(r) { return r.json(); })
        .then(function(data) {
            var sel = document.getElementById('timelapse-select');
            var player = document.getElementById('tl-player');
            var empty = document.getElementById('tl-empty');
            var files = (data && data.timelapses) ? data.timelapses : [];
            if (!sel) return;
            sel.innerHTML = '';
            if (files.length === 0) {
                if (player) player.style.display = 'none';
                if (empty) empty.style.display = 'block';
                return;
            }
            if (player) player.style.display = 'block';
            if (empty) empty.style.display = 'none';
            files.forEach(function(f) {
                var opt = document.createElement('option');
                opt.value = f.filename;
                opt.innerText = f.filename + ' (' + f.size_mb + ' MB)';
                sel.appendChild(opt);
            });
            selectTimelapse(files[0].filename);
        })
        .catch(function() {});
}

function selectTimelapse(filename) {
    var player = document.getElementById('tl-player');
    if (!player || !filename) return;
    player.src = '/timelapse/download/' + encodeURIComponent(filename);
    player.playbackRate = 0.5;
}

function setTlSpeed(rate, btn) {
    var player = document.getElementById('tl-player');
    if (player) player.playbackRate = rate;
    var btns = document.querySelectorAll('.tl-controls .spd-btn');
    for (var i = 0; i < btns.length; i++) btns[i].classList.remove('active');
    if (btn) btn.classList.add('active');
}

/* ---------------- LiveKit WebRTC Stream ---------------- */
function setCamBadge(text, isLive) {
    var badge = document.getElementById('cam-status-badge');
    var txt = document.getElementById('cam-status-text');
    if (txt) txt.innerText = text;
    if (badge) {
        if (isLive) badge.classList.add('live');
        else badge.classList.remove('live');
    }
}

function applyStreamQuality(pub) {
    if (!pub || !window.LivekitClient || !LivekitClient.VideoQuality) return;
    var q = LivekitClient.VideoQuality.MEDIUM;
    if (SETTINGS.livekit_quality === 'low') q = LivekitClient.VideoQuality.LOW;
    else if (SETTINGS.livekit_quality === 'high') q = LivekitClient.VideoQuality.HIGH;
    try { pub.setVideoQuality(q); } catch (e) {}
}

function attachVideoToCurrentStage(el) {
    var fsOpen = document.getElementById('cam-fullscreen-modal').style.display === 'flex';
    var targetWrap = document.getElementById(fsOpen ? 'lk-fs-wrap' : 'lk-video-wrap');
    var otherWrap = document.getElementById(fsOpen ? 'lk-video-wrap' : 'lk-fs-wrap');
    if (otherWrap) otherWrap.innerHTML = '';
    if (targetWrap) {
        targetWrap.innerHTML = '';
        el.autoplay = true;
        el.muted = true;
        el.playsInline = true;
        el.setAttribute('playsinline', '');
        el.setAttribute('muted', '');
        targetWrap.appendChild(el);
        applyStreamRotationAndFit();
        try {
            var playPromise = el.play();
            if (playPromise && typeof playPromise.catch === 'function') {
                playPromise.catch(function() {});
            }
        } catch (e) {}
    }
}

function encodeUtf8(str) {
    if (window.TextEncoder) {
        return new TextEncoder().encode(str);
    }
    var utf8 = unescape(encodeURIComponent(str));
    var arr = new Uint8Array(utf8.length);
    for (var i = 0; i < utf8.length; i++) arr[i] = utf8.charCodeAt(i);
    return arr;
}

function decodeUtf8(bytes) {
    if (window.TextDecoder) {
        try { return new TextDecoder().decode(bytes); } catch (e) {}
    }
    var out = '';
    for (var i = 0; i < bytes.length; i++) out += String.fromCharCode(bytes[i]);
    try { return decodeURIComponent(escape(out)); } catch (e2) { return out; }
}

function sendLkCommand(cmd) {
    if (!lkRoom || lkRoom.state !== 'connected' || !lkRoom.localParticipant) return false;
    try {
        lkRoom.localParticipant.publishData(encodeUtf8(cmd), { reliable: true });
        return true;
    } catch (e) {
        try {
            lkRoom.localParticipant.publishData(encodeUtf8(cmd), 0);
            return true;
        } catch (e2) {}
    }
    return false;
}

function renderCameraControls() {
    var activeLblEl = document.getElementById('cam-active-lbl');
    var fsSwitchLbl = document.getElementById('fs-switch-lbl');
    var shortTxt = activeCamLabel && activeCamLabel !== 'Cam' ? activeCamLabel : 'Wissel Cam';
    var nextSuffix = (camList && camList.length > 1) ? (' (' + camList.length + ')') : '';
    if (activeLblEl) activeLblEl.innerText = shortTxt + nextSuffix;
    if (fsSwitchLbl) fsSwitchLbl.innerText = 'Camera: ' + shortTxt + nextSuffix;

    var t1 = document.getElementById('cam-torch-btn');
    var t2 = document.getElementById('fs-torch-btn');
    if (t1) { if (camTorchOn) t1.classList.add('torch-on'); else t1.classList.remove('torch-on'); }
    if (t2) { if (camTorchOn) t2.classList.add('torch-on'); else t2.classList.remove('torch-on'); }

    var r1 = document.getElementById('cam-room-btn');
    var r2 = document.getElementById('fs-room-btn');
    var multiRoom = lkAvailableRooms && lkAvailableRooms.length > 1;
    var idx = lkAvailableRooms.indexOf(lkConnectedRoomName);
    var roomLabel = '📹 ' + ((idx >= 0 ? idx + 1 : 1)) + '/' + lkAvailableRooms.length;
    if (r1) { r1.style.display = multiRoom ? 'inline-block' : 'none'; r1.innerText = roomLabel; }
    if (r2) { r2.style.display = multiRoom ? 'inline-block' : 'none'; r2.innerText = roomLabel; }
}

function selectCamById(camId, label) {
    if (!camId) return;
    activeCamId = camId;
    if (label) activeCamLabel = label;
    renderCameraControls();
    sendLkCommand('camera:id:' + camId);
}

function switchNextCamera() {
    if (camList && camList.length > 1) {
        var curIdx = -1;
        for (var i = 0; i < camList.length; i++) {
            if (camList[i].id === activeCamId) { curIdx = i; break; }
        }
        var next = camList[(curIdx + 1) % camList.length];
        selectCamById(next.id, next.short || next.name || 'Cam');
        return;
    }
    sendLkCommand('camera:next');
    setTimeout(function() { sendLkCommand('get:cams'); }, 450);
}

function switchNextRoom() {
    if (!lkAvailableRooms || lkAvailableRooms.length < 2) return;
    var curIdx = lkAvailableRooms.indexOf(lkConnectedRoomName);
    var nextRoom = lkAvailableRooms[(curIdx + 1) % lkAvailableRooms.length];
    lkPreferredRoom = nextRoom;
    reconnectLiveKit(true);
}

function toggleCamTorch() {
    camTorchOn = !camTorchOn;
    renderCameraControls();
    sendLkCommand(camTorchOn ? 'torch:on' : 'torch:off');
}

function triggerCamSnapshot() {
    sendLkCommand('cmd:snapshot');
    setCamBadge('FOTO GENOMEN', true);
    setTimeout(function() {
        if (activeVideoEl) setCamBadge('LIVE WEBRTC', true);
    }, 1500);
}

function handleLkDataText(text) {
    if (!text) return;
    if (text.indexOf('"cams_sync"') !== -1) {
        try {
            var parsed = JSON.parse(text);
            if (parsed && parsed.cmd === 'cams_sync') {
                if (parsed.activeId) activeCamId = parsed.activeId;
                if (parsed.activeLabel) activeCamLabel = parsed.activeLabel;
                if (Array.isArray(parsed.cams)) camList = parsed.cams;
                renderCameraControls();
            }
        } catch (e) {}
    } else if (text.indexOf('torch:status:1') === 0) {
        camTorchOn = true;
        renderCameraControls();
    } else if (text === 'torch:status:0') {
        camTorchOn = false;
        renderCameraControls();
    }
}

function reconnectLiveKit(force) {
    if (isSleeping) return;
    if (!SETTINGS.livekit_auto_connect && !force) return;
    if (lkConnecting) return;
    if (!window.LivekitClient || !LivekitClient.Room) {
        setCamBadge('SNAPSHOT MODUS', false);
        return;
    }

    lkConnecting = true;
    var roomUrl = '/api/livekit_room' + (lkPreferredRoom ? ('?room=' + encodeURIComponent(lkPreferredRoom)) : '');
    apiFetch(roomUrl)
        .then(function(r) { return r.json(); })
        .then(function(info) {
            if (info && Array.isArray(info.rooms)) {
                lkAvailableRooms = info.rooms;
                renderCameraControls();
            }
            if (!info || !info.active || !info.token || !info.room_name) {
                lkConnecting = false;
                if (lkRoom) {
                    try { lkRoom.disconnect(); } catch (e) {}
                    lkRoom = null;
                    lkConnectedRoomName = null;
                    activeVideoEl = null;
                }
                setCamBadge('STANDBY', false);
                return;
            }
            if (!force && lkRoom && lkConnectedRoomName === info.room_name && lkRoom.state === 'connected') {
                lkConnecting = false;
                return;
            }
            if (lkRoom) {
                try { lkRoom.disconnect(); } catch (e) {}
                lkRoom = null;
            }

            setCamBadge('VERBINDEN...', false);
            var wsProto = location.protocol === 'https:' ? 'wss://' : 'ws://';
            var wsUrl = wsProto + location.hostname + ':' + (info.ws_port || 7880);
            var room = new LivekitClient.Room({ adaptiveStream: true, dynacast: true });

            room.on(LivekitClient.RoomEvent.TrackSubscribed, function(track, pub) {
                if (track.kind === 'video') {
                    var el = track.attach();
                    activeVideoEl = el;
                    activeVideoPub = pub;
                    applyStreamQuality(pub);
                    attachVideoToCurrentStage(el);
                    setCamBadge('LIVE WEBRTC', true);
                }
            });
            room.on(LivekitClient.RoomEvent.TrackUnsubscribed, function(track) {
                if (track.kind === 'video') {
                    track.detach();
                    activeVideoEl = null;
                    activeVideoPub = null;
                    document.getElementById('lk-video-wrap').innerHTML = '';
                    document.getElementById('lk-fs-wrap').innerHTML = '';
                    setCamBadge('CAM GEPAUZEERD', false);
                }
            });
            room.on(LivekitClient.RoomEvent.DataReceived, function(payload) {
                try {
                    handleLkDataText(decodeUtf8(payload));
                } catch (e) {}
            });
            room.on(LivekitClient.RoomEvent.Disconnected, function() {
                lkConnectedRoomName = null;
                activeVideoEl = null;
                setCamBadge('VERBROKEN', false);
            });

            room.connect(wsUrl, info.token)
                .then(function() {
                    lkRoom = room;
                    lkConnectedRoomName = info.room_name;
                    lkConnecting = false;
                    setCamBadge('LIVE VERBONDEN', true);
                    renderCameraControls();
                    setTimeout(function() { sendLkCommand('get:cams'); }, 450);
                    if (room.remoteParticipants && typeof room.remoteParticipants.forEach === 'function') {
                        room.remoteParticipants.forEach(function(rp) {
                            if (rp.trackPublications && typeof rp.trackPublications.forEach === 'function') {
                                rp.trackPublications.forEach(function(pub) {
                                    if (pub.track && pub.track.kind === 'video' && !activeVideoEl) {
                                        var el = pub.track.attach();
                                        activeVideoEl = el;
                                        activeVideoPub = pub;
                                        applyStreamQuality(pub);
                                        attachVideoToCurrentStage(el);
                                        setCamBadge('LIVE WEBRTC', true);
                                    }
                                });
                            }
                        });
                    }
                })
                .catch(function(err) {
                    lkConnecting = false;
                    setCamBadge('WEBRTC FOUT', false);
                    console.log('LK connect err:', err);
                });
        })
        .catch(function() {
            lkConnecting = false;
        });
}

function openCamFullscreen() {
    document.getElementById('cam-fullscreen-modal').style.display = 'flex';
    if (activeVideoEl) attachVideoToCurrentStage(activeVideoEl);
    applyStreamRotationAndFit();
    renderCameraControls();
    if (!camList || camList.length === 0) sendLkCommand('get:cams');
}

function closeCamFullscreen() {
    document.getElementById('cam-fullscreen-modal').style.display = 'none';
    if (activeVideoEl) attachVideoToCurrentStage(activeVideoEl);
    applyStreamRotationAndFit();
}

function refreshFallbackSnapshot() {
    if (isSleeping || activeVideoEl) return;
    var url = '/camera/snapshot?t=' + Date.now();
    var f1 = document.getElementById('kweekcam-feed');
    if (f1) f1.src = url;
    var fsModal = document.getElementById('cam-fullscreen-modal');
    var f2 = document.getElementById('kweekcam-fs-feed');
    if (f2 && fsModal && fsModal.style.display === 'flex') f2.src = url;
}

/* ---------------- Boot ---------------- */
window.addEventListener('DOMContentLoaded', function() {
    ['touchstart', 'mousedown', 'keydown', 'scroll'].forEach(function(evt) {
        window.addEventListener(evt, resetActivity, { passive: true });
    });
    initSwipeListener();
    window.addEventListener('resize', applyStreamRotationAndFit);
    loadSettings();
    fetchLiveData();
    reconnectLiveKit(false);

    setInterval(fetchLiveData, 2500);
    setInterval(tickCountdowns1s, 1000);
    setInterval(refreshFallbackSnapshot, 2500);
    setInterval(function() {
        if (!isSleeping && (!lkRoom || lkRoom.state !== 'connected')) {
            reconnectLiveKit(false);
        }
    }, 6000);
});


function changeCleanroomPassword() {
    var curEl = document.getElementById('auth-cur-pw');
    var newEl = document.getElementById('auth-new-pw');
    var msgEl = document.getElementById('auth-msg');
    var curPw = curEl ? curEl.value : '';
    var newPw = newEl ? newEl.value : '';
    if (!curPw || newPw.length < 6) {
        if (msgEl) { msgEl.style.color = '#ff8e88'; msgEl.innerText = 'Vul huidig wachtwoord en nieuw wachtwoord (min. 6 tekens) in.'; }
        return;
    }
    apiFetch('/api/auth/change_password', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ current_password: curPw, new_password: newPw })
    })
    .then(function(r) { return r.json().then(function(d) { return { status: r.status, data: d }; }); })
    .then(function(res) {
        if (res.status === 200 && res.data && res.data.success) {
            if (curEl) curEl.value = '';
            if (newEl) newEl.value = '';
            if (msgEl) { msgEl.style.color = '#3fb950'; msgEl.innerText = res.data.message || 'Wachtwoord gewijzigd!'; }
        } else {
            if (msgEl) { msgEl.style.color = '#ff8e88'; msgEl.innerText = (res.data && res.data.error) ? res.data.error : 'Wijzigen mislukt.'; }
        }
    })
    .catch(function() {
        if (msgEl) { msgEl.style.color = '#ff8e88'; msgEl.innerText = 'Verbindingsfout.'; }
    });
}

function logoutCleanroom() {
    fetch('/api/auth/logout', { method: 'POST' })
        .then(function() { redirectToLogin(); })
        .catch(function() { redirectToLogin(); });
}


/* ---------------- 24h Climate History SVG Charts ---------------- */
function setHistoryHours(hrs, btn) {
    historyHours = hrs;
    var btns = document.querySelectorAll('#hist-filters .filter-pill');
    for (var i = 0; i < btns.length; i++) btns[i].classList.remove('active');
    if (btn) btn.classList.add('active');
    loadClimateHistory();
}

function setBottomChartMetric(metric, btn) {
    bottomChartMetric = metric || 'vpd';
    var b1 = document.getElementById('btn-metric-vpd');
    var b2 = document.getElementById('btn-metric-co2');
    if (b1) b1.classList.remove('active');
    if (b2) b2.classList.remove('active');
    if (btn) btn.classList.add('active');
    if (lastHistoryData) renderHistoryCharts(lastHistoryData);
}

function fmtChartTime(ts) {
    if (!ts) return '';
    var d = new Date(ts * 1000);
    return pad2(d.getHours()) + ':' + pad2(d.getMinutes());
}

function buildSparklineSvg(points, key, color, targetVal, unit, gradId) {
    var valid = [];
    for (var i = 0; i < points.length; i++) {
        if (points[i][key] !== null && points[i][key] !== undefined) {
            valid.push({ ts: points[i].ts, val: Number(points[i][key]) });
        }
    }
    if (valid.length === 0) {
        return '<div class="empty-msg" style="padding:10px;font-size:9.5px;">Nog geen meetpunten — verzamelt elke minuut...</div>';
    }
    if (valid.length === 1) {
        valid.push({ ts: valid[0].ts + 60, val: valid[0].val });
    }

    var W = 320, H = 96;
    var PAD_L = 34, PAD_R = 8, PAD_T = 10, PAD_B = 16;
    var plotW = W - PAD_L - PAD_R;
    var plotH = H - PAD_T - PAD_B;

    var minV = valid[0].val, maxV = valid[0].val;
    for (var j = 1; j < valid.length; j++) {
        if (valid[j].val < minV) minV = valid[j].val;
        if (valid[j].val > maxV) maxV = valid[j].val;
    }
    if (targetVal !== null && targetVal !== undefined) {
        if (targetVal < minV) minV = targetVal;
        if (targetVal > maxV) maxV = targetVal;
    }
    var diff = maxV - minV;
    var padRange = diff < 0.2 ? 0.5 : diff * 0.14;
    minV -= padRange;
    maxV += padRange;
    var span = Math.max(0.01, maxV - minV);

    var coords = [];
    for (var k = 0; k < valid.length; k++) {
        var cx = PAD_L + (k / (valid.length - 1)) * plotW;
        var cy = PAD_T + plotH - ((valid[k].val - minV) / span) * plotH;
        coords.push({ x: cx, y: cy, ts: valid[k].ts });
    }

    // Smooth quadratic Bezier path
    var lineD = 'M ' + coords[0].x.toFixed(1) + ' ' + coords[0].y.toFixed(1);
    for (var m = 0; m < coords.length - 1; m++) {
        var p0 = coords[m];
        var p1 = coords[m + 1];
        var midX = ((p0.x + p1.x) / 2).toFixed(1);
        var midY = ((p0.y + p1.y) / 2).toFixed(1);
        if (m === 0) {
            lineD += ' L ' + midX + ' ' + midY;
        } else {
            lineD += ' Q ' + p0.x.toFixed(1) + ' ' + p0.y.toFixed(1) + ' ' + midX + ' ' + midY;
        }
    }
    var lastC = coords[coords.length - 1];
    lineD += ' L ' + lastC.x.toFixed(1) + ' ' + lastC.y.toFixed(1);

    var bottomY = (PAD_T + plotH).toFixed(1);
    var areaD = lineD + ' L ' + lastC.x.toFixed(1) + ' ' + bottomY + ' L ' + coords[0].x.toFixed(1) + ' ' + bottomY + ' Z';

    // Gridlines (3 levels: top, mid, bottom)
    var midV = (minV + maxV) / 2;
    var dec = (key === 'co2') ? 0 : (key === 'vpd' ? 2 : 1);
    var gridHtml = '';
    var levels = [
        { y: PAD_T, lbl: maxV.toFixed(dec) + unit },
        { y: PAD_T + plotH / 2, lbl: midV.toFixed(dec) + unit },
        { y: PAD_T + plotH, lbl: minV.toFixed(dec) + unit }
    ];
    for (var g = 0; g < levels.length; g++) {
        var gy = levels[g].y.toFixed(1);
        gridHtml += '<line x1="' + PAD_L + '" y1="' + gy + '" x2="' + (W - PAD_R) + '" y2="' + gy + '" stroke="rgba(255,255,255,0.08)" stroke-dasharray="2,3" stroke-width="1"/>';
        gridHtml += '<text x="' + (PAD_L - 4) + '" y="' + (levels[g].y + 3).toFixed(1) + '" text-anchor="end" fill="#64748b" font-size="8" font-family="monospace">' + levels[g].lbl + '</text>';
    }

    // Target line
    var targetHtml = '';
    if (targetVal !== null && targetVal !== undefined) {
        var ty = PAD_T + plotH - ((targetVal - minV) / span) * plotH;
        if (ty >= PAD_T && ty <= PAD_T + plotH) {
            targetHtml = '<line x1="' + PAD_L + '" y1="' + ty.toFixed(1) + '" x2="' + (W - PAD_R) + '" y2="' + ty.toFixed(1) + '" stroke="rgba(255,255,255,0.35)" stroke-dasharray="4,3" stroke-width="1"/>';
        }
    }

    // X-axis time labels (start, mid, end)
    var tStart = fmtChartTime(valid[0].ts);
    var tMid = fmtChartTime(valid[Math.floor(valid.length / 2)].ts);
    var tEnd = fmtChartTime(valid[valid.length - 1].ts);
    var xAxisHtml =
        '<text x="' + PAD_L + '" y="' + (H - 3) + '" text-anchor="start" fill="#64748b" font-size="8" font-family="monospace">' + tStart + '</text>' +
        '<text x="' + (PAD_L + plotW / 2).toFixed(1) + '" y="' + (H - 3) + '" text-anchor="middle" fill="#64748b" font-size="8" font-family="monospace">' + tMid + '</text>' +
        '<text x="' + (W - PAD_R) + '" y="' + (H - 3) + '" text-anchor="end" fill="#64748b" font-size="8" font-family="monospace">' + tEnd + '</text>';

    return '<svg viewBox="0 0 ' + W + ' ' + H + '" preserveAspectRatio="none">' +
        '<defs>' +
            '<linearGradient id="' + gradId + '" x1="0" y1="0" x2="0" y2="1">' +
                '<stop offset="0%" stop-color="' + color + '" stop-opacity="0.42"/>' +
                '<stop offset="100%" stop-color="' + color + '" stop-opacity="0.02"/>' +
            '</linearGradient>' +
        '</defs>' +
        gridHtml +
        targetHtml +
        '<path d="' + areaD + '" fill="url(#' + gradId + ')"/>' +
        '<path d="' + lineD + '" fill="none" stroke="' + color + '" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/>' +
        '<circle cx="' + lastC.x.toFixed(1) + '" cy="' + lastC.y.toFixed(1) + '" r="4" fill="' + color + '" stroke="#0B0E14" stroke-width="1.5"/>' +
        xAxisHtml +
    '</svg>';
}

function renderHistoryCharts(data) {
    var pts = (data && data.points) ? data.points : [];
    var st = (data && data.stats) ? data.stats : {};
    var tTarget = (cachedData && cachedData.climate) ? cachedData.climate.target_temp : null;
    var hTarget = (cachedData && cachedData.climate) ? cachedData.climate.target_hum : null;

    var sT = document.getElementById('stats-temp');
    var sH = document.getElementById('stats-hum');
    var sV = document.getElementById('stats-vpd');
    if (sT) sT.innerText = st.temp_min !== null ? ('Min ' + st.temp_min + '° • Gem ' + st.temp_avg + '° • Max ' + st.temp_max + '° (' + pts.length + 'p)') : 'Geen data';
    if (sH) sH.innerText = st.hum_min !== null ? ('Min ' + st.hum_min + '% • Gem ' + st.hum_avg + '% • Max ' + st.hum_max + '%') : 'Geen data';
    if (sV) sV.innerText = 'Gem VPD: ' + (st.vpd_avg !== null ? st.vpd_avg + ' kPa' : '--') + ' • Max CO2: ' + (st.co2_max !== null ? st.co2_max + ' PPM' : '--');

    var lastPt = pts.length > 0 ? pts[pts.length - 1] : null;
    var nT = document.getElementById('now-chart-temp');
    var nH = document.getElementById('now-chart-hum');
    var nV = document.getElementById('now-chart-vpd');
    if (nT) nT.innerText = (lastPt && lastPt.temp !== null && lastPt.temp !== undefined) ? (lastPt.temp + '°') : '--°';
    if (nH) nH.innerText = (lastPt && lastPt.hum !== null && lastPt.hum !== undefined) ? (lastPt.hum + '%') : '--%';
    if (nV) {
        if (bottomChartMetric === 'co2') {
            nV.innerText = (lastPt && lastPt.co2 !== null && lastPt.co2 !== undefined) ? (lastPt.co2 + ' PPM') : '-- PPM';
        } else {
            nV.innerText = (lastPt && lastPt.vpd !== null && lastPt.vpd !== undefined) ? (lastPt.vpd + ' kPa') : '-- kPa';
        }
    }

    var cT = document.getElementById('chart-temp');
    var cH = document.getElementById('chart-hum');
    var cV = document.getElementById('chart-vpd');
    if (cT) cT.innerHTML = buildSparklineSvg(pts, 'temp', '#58A6FF', tTarget, '°', 'gradTemp');
    if (cH) cH.innerHTML = buildSparklineSvg(pts, 'hum', '#3FB950', hTarget, '%', 'gradHum');
    if (cV) {
        if (bottomChartMetric === 'co2') {
            cV.innerHTML = buildSparklineSvg(pts, 'co2', '#D29922', 1000, '', 'gradCo2');
        } else {
            cV.innerHTML = buildSparklineSvg(pts, 'vpd', '#A371F7', 0.35, '', 'gradVpd');
        }
    }
}

function loadClimateHistory() {
    apiFetch('/api/climate_history?hours=' + historyHours)
        .then(function(r) { return r.json(); })
        .then(function(data) {
            lastHistoryData = data;
            renderHistoryCharts(data);
        })
        .catch(function() {});
}

/* ---------------- Lab Checklist & Notes ---------------- */
function renderLabNotes(data) {
    if (!data) return;
    var chkWrap = document.getElementById('lab-checklist-list');
    var notesWrap = document.getElementById('lab-notes-list');
    var progEl = document.getElementById('chk-progress');
    var list = data.checklist || [];
    var doneCount = 0;
    var chkHtml = '';
    for (var i = 0; i < list.length; i++) {
        var it = list[i];
        if (it.done) doneCount++;
        chkHtml += '<div class="chk-item ' + (it.done ? 'done' : '') + '" onclick="toggleChecklistItem(\'' + it.id + '\')">' +
            '<div class="chk-left">' +
                '<span class="chk-box">' + (it.done ? '✓' : '') + '</span>' +
                '<span class="chk-txt">' + it.text + '</span>' +
            '</div>' +
            '<button type="button" class="chk-del" onclick="event.stopPropagation(); deleteChecklistItem(\'' + it.id + '\')">✕</button>' +
        '</div>';
    }
    if (chkWrap) chkWrap.innerHTML = chkHtml || '<div class="empty-msg">Geen checklist items</div>';
    if (progEl) progEl.innerText = doneCount + '/' + list.length;

    // Batch attention strip (batches >= 14 dagen of >= 90% gekoloniseerd)
    var attnEl = document.getElementById('batch-attention-strip');
    if (attnEl && cachedData && cachedData.batches) {
        var attn = [];
        cachedData.batches.forEach(function(b) {
            if ((b.daysActive !== null && b.daysActive >= 14) || (b.colonizationPercent || 0) >= 90) {
                attn.push(b.strainName + ' #' + b.batchNumber + ' (Dag ' + (b.daysActive || 0) + ')');
            }
        });
        if (attn.length > 0) {
            attnEl.style.display = 'block';
            attnEl.innerText = '🍄 Oogst/Fruiting check: ' + attn.slice(0, 3).join(' • ');
        } else {
            attnEl.style.display = 'none';
        }
    }

    var notes = data.notes || [];
    var nHtml = '';
    for (var j = 0; j < notes.length; j++) {
        var n = notes[j];
        nHtml += '<div class="note-card">' +
            '<div><span class="log-time">' + (n.time || '') + '</span>' + n.text + '</div>' +
            '<button type="button" class="chk-del" onclick="deleteLabNote(\'' + n.id + '\')">✕</button>' +
        '</div>';
    }
    if (notesWrap) notesWrap.innerHTML = nHtml || '<div class="empty-msg" style="padding:12px;">Nog geen labnotities vandaag</div>';
}

function loadLabNotes() {
    apiFetch('/api/lab_notes')
        .then(function(r) { return r.json(); })
        .then(function(data) { renderLabNotes(data); })
        .catch(function() {});
}

function postLabNoteAction(payload) {
    return apiFetch('/api/lab_notes', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(payload)
    })
    .then(function(r) { return r.json(); })
    .then(function(res) { if (res && res.data) renderLabNotes(res.data); });
}

function toggleChecklistItem(id) { postLabNoteAction({ action: 'toggle_check', id: id }); }
function resetLabChecklist() { postLabNoteAction({ action: 'reset_checks' }); }
function deleteChecklistItem(id) { postLabNoteAction({ action: 'del_check', id: id }); }
function deleteLabNote(id) { postLabNoteAction({ action: 'del_note', id: id }); }

function addChecklistItem() {
    var inp = document.getElementById('new-chk-input');
    if (!inp || !inp.value.trim()) return;
    postLabNoteAction({ action: 'add_check', text: inp.value.trim() }).then(function() { inp.value = ''; });
}

function addLabNote() {
    var inp = document.getElementById('new-note-input');
    if (!inp || !inp.value.trim()) return;
    postLabNoteAction({ action: 'add_note', text: inp.value.trim() }).then(function() { inp.value = ''; });
}

/* ---------------- Fullscreen Tap-to-Focus & Zoom ---------------- */
function setFsZoom(z, btn) {
    fsZoomScale = z || 1;
    applyStreamRotationAndFit();
    var btns = document.querySelectorAll('#fs-zoom-group .cam-lens-pill');
    for (var i = 0; i < btns.length; i++) btns[i].classList.remove('active');
    if (btn) btn.classList.add('active');
}

function handleFsStageTap(ev) {
    var stage = document.getElementById('fs-video-stage');
    if (!stage || !ev) return;
    var rect = stage.getBoundingClientRect();
    if (!rect || rect.width <= 0 || rect.height <= 0) return;
    var xPx = ev.clientX - rect.left;
    var yPx = ev.clientY - rect.top;
    var fx = Math.max(0.02, Math.min(0.98, xPx / rect.width));
    var fy = Math.max(0.02, Math.min(0.98, yPx / rect.height));

    var ring = document.getElementById('fs-focus-ring');
    if (ring) {
        ring.style.left = xPx + 'px';
        ring.style.top = yPx + 'px';
        ring.style.display = 'block';
        ring.classList.remove('fs-focus-ring');
        void ring.offsetWidth;
        ring.classList.add('fs-focus-ring');
        setTimeout(function() { ring.style.display = 'none'; }, 950);
    }
    sendLkCommand('focus:' + fx.toFixed(3) + ',' + fy.toFixed(3));
}
