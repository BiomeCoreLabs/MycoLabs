# MycoLab — Project Tijdlijn & Status Log

Dit bestand houdt doorlopend bij **wat er is gedaan**, **wat er lokaal klaarstaat (maar nog niet gepusht is)** en **wat er nog openstaat** — ook als chats verdwijnen, credits opraken of een ander AI-model/account het overneemt.

> **Laatst bijgewerkt:** 2026-12-08  
> **GitHub Remote (`origin/main`):** `https://github.com/BiomeCoreLabs/MycoLabs.git` (bijgewerkt naar `v1.1.0`)

---

## 1. Huidige Status in één oogopslag

| Onderdeel | Status | Details |
| :--- | :--- | :--- |
| **iOS App (`MycoLab` + Widget)** | ✅ Bouwt & Test OK | 0 errors, 0 warnings, **49/49 tests geslaagd** (laatst gecheckt 2026-12-08) |
| **macOS (`My Mac (Mac Catalyst)`)** | ✅ Bouwt OK | 0 errors (laatst gecheckt 2026-12-08); bestaande `docs/MycoLab-macOS.dmg` stamt van 2026-11-28 |
| **Pi Server & Galaxy S6 WallPanel Pro** | ✅ Compleet & Syntax OK | `PiServer/bridge.py`, `kiosk_cockpit.py`, `kiosk_auth.py`, `PiServer/static/` |
| **Custom Mesh LLM & Swarm Compute** | 🟡 Architectuur/UI klaar, nog gesimuleerd | `MycoMeshAIComputeCoordinator.swift` + per-device toggle staan klaar; fysieke besturing draait in **v1.1.0** bewust op het **Regelsysteem (Fase 1 Co-Pilot)**. Echte Pi-mesh + Custom LLM is Fase 2 op de roadmap |
| **Website (`web/` & `docs/`)** | ✅ Gesynchroniseerd | `web/` (BiomeCore Labs + `app.html` werkstation) gespiegeld naar `docs/` voor GitHub Pages |
| **GitHub (`origin/main`)** | ✅ Gelijkgetrokken | Alle lokale code, docs & changelog gecommit en gepusht naar `origin/main` |

---

## 2. Chronologische Tijdlijn (Gedaan vs. Nog Open)

### 2026-11-23 — Backup branch `local-backup-main` (`70b98a3`)
- ✅ Vroege feature-branch met o.a. Live Activities Dynamic Island, PDF Batch Certificates, Day/Night Climate Profiles & Voice Harvest Logging (later grotendeels geïntegreerd in `main`).

### 2026-11-27 — `v1.0.0-beta` (`72f3700`)
- ✅ Officiële Public Beta Release + interactieve webapp-demo, App Store metadata & documentatie (`README.md`, `CHANGELOG.md`, `DEVELOPER_AGENT_HANDBOOK.md`, `BIOMECORE_LABS_PROFILE.md`, `AppStoreAssets/`).

### 2026-11-28 — LiveKit Pi Server, Widgets, Onboarding & `v1.1.0` macOS/iOS Builds (`ba55092`)
- ✅ LiveKit Pi Server (`PiServer/install_livekit.sh`, `camera_publisher.py`), dynamic transport fallback & network auto-discovery + QR pairing.
- ✅ In-place widget controls (`MycoLabWidget/`), clean blank-lab onboarding, native Mac shortcuts & cached sensor telemetry.
- ✅ `v1.1.0` builds gegenereerd in `build/` (`MycoLab-macOS.dmg`, `build/release/MycoLab-macOS-v1.1.0.zip`, `MycoLab-iPad-v1.1.0.ipa`, `build/archive/*.xcarchive`) en `docs/MycoLab-macOS.dmg` gepusht naar GitHub (`ba55092`).

### 2026-11-28 (avond) t/m 2026-12-02 — Lokaal Vervolgwerk
- ✅ **Web Werkstation & BiomeCore Portal (`web/`)**: `web/index.html` bijgewerkt naar BiomeCore Labs portaal; MycoLabs MacBook Werkstation verplaatst naar `web/app.html`, `web/app.css`, `web/app.js`, `web/site.css`.
- ✅ **Distributed Mesh AI Compute Basis (`MycoLab/MycoMeshAIComputeCoordinator.swift`)**: Coördinator, datamodellen (`MycoMeshNodeProfile`, `MycoAICoPilotInsight`) en `MycoMeshClusterHUDView` gebouwd met per-device rekenkracht-toggle (`isLocalComputeContributionEnabled`), Fase 1 Co-Pilot (regelsysteem beschermt) en Fase 2 Autonoom. *(Netwerkkoppeling + echt model staan open voor de volgende fase.)*
- ✅ **iCloud & Cross-Device Backup Manager (`MycoLab/MycoCloudBackupManagerView.swift`, `MycoStore.swift`)**: Visuele snapshot-kiezer (`MycoCloudBackupManagerSheet`) en snapshot/restore-logica.
- ✅ **NFC Badges & Studio ("NFC Tools"-stijl) (`MycoLab/MycoNFCManager.swift`, `MycoLab/MycoLabNFCBadgeViews.swift`)**: NDEF-lezer/schrijver, Wi-Fi config records, Pi NFC tap-URI's, `MycoLabBadgeHUDSheet`, `MycoNFCProgrammerSheet`, URL-handling in `MyApp.swift` en `INFOPLIST_KEY_NFCReaderUsageDescription`.
- ✅ **Pi Server & Samsung Galaxy S6 WallPanel Pro Cleanroom UI**: `PiServer/kiosk_cockpit.py`, `PiServer/kiosk_auth.py`, `PiServer/static/` en `mycolab_hub.py` gebouwd en gekoppeld in `PiServer/bridge.py`.
- ✅ **UI-opschoning, NL/EN lokalisatie & `shelfLocation`**: Opschoning van Dashboard, Tools, ClassicLab, Settings, Tuya en Widgets, plus `shelfLocation` op `GrowProject`.
- ⏸️ Werk gepauzeerd rond 2026-12-02 wegens credits (op 2026-12-05 alleen Finder `.DS_Store` in `build/` aangeraakt).

### 2026-12-08 — Herstart, Build-Fixes & `v1.1.0` GitHub Release (Rule-Engine Edition)
- ✅ Volledige scan uitgevoerd van alle bestanden op schijf (Swift, Widget, Tests, PiServer, `web/`, `docs/`, `build/`).
- ✅ **3 compile-fouten opgelost** (`GrowPhase.localizedTitle`, `db.language` in `MycoWidgetDataManager.swift`, `localizeCultureMedia` in `MycoStore.swift`).
- ✅ **Geverifieerd**: iOS build OK (0 errors, 0 warnings), **49/49 unit tests geslaagd**, Mac Catalyst build OK, PiServer Python `py_compile` OK.
- ✅ `web/` gesynchroniseerd naar `docs/` voor GitHub Pages (`docs/MycoLab-macOS.dmg` behouden).
- ✅ `CHANGELOG.md` bijgewerkt voor `v1.1.0` (expliciet gedocumenteerd als **Deterministic Rule Engine / Phase 1 Co-Pilot**, met **Custom Mesh LLM / Phase 2** als volgende stap).
- ✅ `PROJECT_TIMELINE.md` aangemaakt, gekoppeld in `.agents/skills/mycolab-agent.md`, en alles gecommit & gepusht naar GitHub (`origin/main`).

---

## 3. Openstaande Punten / Volgende Stappen (TODO)

- [ ] **Echt Custom Mesh LLM bouwen (Ultieme doel: van Regelsysteem naar zelflerende Swarm AI)**:
  - **Pi Mainframe (`PiServer/`)**: Echte `/api/mesh/register`, `/api/mesh/nodes`, `/api/mesh/tasks` en `/api/mesh/insights` endpoints bouwen op de Raspberry Pi als centrale 24/7 coordinator + dataverzamelaar (incl. training/feedback-log van sensorhistorie + relay-effecten).
  - **Distributed Compute op Gekoppelde Devices**: Echte aanmelding + heartbeat vanuit MacBook/iPhone/iPad via LAN/Tailscale, die `isLocalComputeContributionEnabled` respecteert (wanneer uitgeschakeld krijgt dat toestel geen AI-taken en spaart het batterij).
  - **Kleinschalig Custom LLM / ML Engine**: Werkende lichte LLM/ML-inference (bijv. Apple FoundationModels / CoreML / lokaal gekwantiseerd mycologie-model op Mac/iPhone of lichte model-worker) die naast het veilige regelsysteem echte Co-Pilot voorspellingen draait, leert van je eigen tent-fysica (VPD, mist-bezinking, FAE-daling) en uiteindelijk Fase 2 (*Autonomous MycoOS*) kan overnemen.
- [ ] **Nieuwe macOS DMG & `.ipa` bouwen (indien gewenst)**: Verse `MycoLab-macOS.dmg` bouwen vanuit de laatste `v1.1.0`-code ter vervanging van de 28-nov DMG in `docs/MycoLab-macOS.dmg`.
- [ ] **Hardware / Deploy check (buiten Git)**: Controleren of de nieuwste `PiServer/` bestanden (`bridge.py`, `kiosk_cockpit.py`, `kiosk_auth.py`, `static/`) ook al op de Raspberry Pi zelf draaien richting de Galaxy S6 WallPanel Pro.
