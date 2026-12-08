# MycoLab — Project Tijdlijn & Status Log

Dit bestand houdt doorlopend bij **wat er is gedaan**, **wat er lokaal klaarstaat (maar nog niet gepusht is)** en **wat er nog openstaat** — ook als chats verdwijnen, credits opraken of een ander AI-model/account het overneemt.

> **Laatst bijgewerkt:** 2026-12-08  
> **GitHub Remote (`origin/main`):** `https://github.com/BiomeCoreLabs/MycoLabs.git` (`v1.1.0` op `8ea2f02`; lokaal vervolgwerk voor Mesh Stap 1 klaar)

---

## 1. Huidige Status in één oogopslag

| Onderdeel | Status | Details |
| :--- | :--- | :--- |
| **iOS App (`MycoLab` + Widget)** | ✅ Bouwt & Test OK | 0 errors, 0 warnings, **49/49 tests geslaagd** (laatst gecheckt 2026-12-08) |
| **Pi Server & Galaxy S6 WallPanel Pro** | ✅ Compleet & Syntax OK | `PiServer/bridge.py`, `kiosk_cockpit.py`, `kiosk_auth.py`, `PiServer/static/` |
| **Custom Mesh AI — Stap 1 (Pi Coordinator & Live Nodes)** | ✅ Gebouwd (Lokaal) | `PiServer/mesh_coordinator.py` + echte `/api/mesh/*` sync in `MycoMeshAIComputeCoordinator.swift` (Camera-iPhone = Edge AI met thermische bescherming, Persoonlijke iPhone = batterij-besparend default UIT, Galaxy S6 = Kiosk Viewer, Pi 3B = Mainframe + tent-ervaringen logger) |
| **Custom Mesh LLM — Stap 2 (Co-Pilot AI Engine)** | 🟡 Volgende stap | Edge AI analyse op de Camera-iPhone (Apple `FoundationModels` + tent-fysica uit `/api/mesh/history`) die echte `/api/mesh/insights` terugstuurt naar de Pi |
| **Website (`web/` & `docs/`)** | ✅ Gesynchroniseerd | `web/` & `docs/` gelijkgetrokken op `8ea2f02` |

---

## 2. Chronologische Tijdlijn (Gedaan vs. Nog Open)

### 2026-11-23 t/m 2026-11-28 — `v1.0.0-beta` → `ba55092`
- ✅ Core MycoLab iOS/macOS app, LiveKit Pi Server, Widgets, Onboarding en eerste DMG (`ba55092`).

### 2026-11-28 t/m 2026-12-08 — `v1.1.0` Release (`8ea2f02`, gepusht op GitHub)
- ✅ NFC Badges & Studio, iCloud Snapshot Backup Manager, Galaxy S6 WallPanel Pro Cleanroom Cockpit + Auth, UI-opschoning, `web/` → `docs/` sync, `CHANGELOG.md` (`v1.1.0` Rule-Engine Edition), `PROJECT_TIMELINE.md` en 3 build-fixes.

### 2026-12-08 (vervolg) — Custom Mesh AI Stap 1: Echte Pi-Mesh Coordinator & Camera-iPhone Edge Setup
- ✅ **Architectuur scherp gezet op echte lab-hardware (zonder MacBook)**:
  - **Raspberry Pi 3B (1 GB RAM)**: 24/7 Mainframe Coordinator, Rules Engine & Tent-Geheugen.
  - **Dedicated Camera iPhone (aan lader in kweekruimte)**: "Free real estate" Edge AI node (standaard AAN, maar met automatische thermische beveiliging `thermalState` + lage prioriteit zodat livestream/timelapse nooit haperen).
  - **Persoonlijke Monitor-iPhone**: Standaard UIT (`isLocalComputeContributionEnabled = false`) om batterij/warmte te sparen (1-klik omzetbaar).
  - **Samsung Galaxy S6 (WallPanel Pro)**: Automatisch geregistreerd als `VIEWER / KIOSK` zonder AI-belasting.
- ✅ **`PiServer/mesh_coordinator.py` + hooks in `PiServer/bridge.py`**:
  - Endpoints `/api/mesh/register`, `/api/mesh/nodes`, `/api/mesh/history`, `/api/mesh/insights`.
  - Logt echte schakelacties + sensoruitkomsten (`mesh_experiences.json`) en berekent adaptieve tent-fysica (`avg_humidifier_delta_pct`, `avg_fae_delta_pct`).
- ✅ **`MycoLab/MycoMeshAIComputeCoordinator.swift`**:
  - Echte HTTP-registratie & node-sync tegen de Pi, stabiele device ID, live Pi-verbindingsstatus en tent-geheugen metrics in `MycoMeshClusterHUDView`.
- ✅ **Geverifieerd**: iOS build OK (0 errors, 0 warnings), **49/49 unit tests geslaagd**, Python `py_compile` & `mesh_coordinator` unit smoke-test geslaagd.

---

## 3. Openstaande Punten / Volgende Stappen (TODO)

- [ ] **Custom Mesh AI — Stap 2: Echte Co-Pilot Engine op Camera-iPhone (`FoundationModels` + Tent-Fysica)**:
  - De Dedicated Camera iPhone haalt periodiek `/api/mesh/history` op (alleen als `isLocalComputeContributionEnabled == true`, niet thermisch begrensd, en buiten piekbelasting van de camera).
  - Draait on-device AI (`FoundationModels` + analyse van de Pi-tentfysica) om echte voorspellingen en adviezen te genereren en te posten naar `POST /api/mesh/insights`.
  - De Pi (`run_autopilot_tick`) vergelijkt deze voorspellingen met de daadwerkelijke regelacties (*Co-Pilot Agreement %*).
- [ ] **Custom Mesh AI — Stap 3: Zelflerende Fase 2 (Autonoom MycoOS)**:
  - Zodra Co-Pilot betrouwbaar blijkt, kan Fase 2 gecontroleerd het stokje overnemen.
- [ ] **Deploy op Raspberry Pi & Push Stap 1 naar GitHub**:
  - `PiServer/mesh_coordinator.py` en `PiServer/bridge.py` deployen naar de Pi zodat de live tent direct begint met het verzamelen van `mesh_experiences.json`.
  - Zodra Stap 1/2 getest is op de hardware, netjes committen en pushen naar `origin/main`.
