# MycoLab — Project Tijdlijn & Status Log

Dit bestand houdt doorlopend bij **wat er is gedaan**, **wat er lokaal klaarstaat (maar nog niet gepusht is)** en **wat er nog openstaat** — ook als chats verdwijnen, credits opraken of een ander AI-model/account het overneemt.

> **Laatst bijgewerkt:** 2026-12-09  
> **GitHub Remote (`origin/main`):** `https://github.com/BiomeCoreLabs/MycoLabs.git` (`3c831a7` voor Mesh Stap 1; `dafb673` voor Mesh Stap 2 Live Hardware; MycoAI Forge Studio toegevoegd)

---

## 1. Huidige Status in één oogopslag

| Onderdeel | Status | Details |
| :--- | :--- | :--- |
| **iOS App (`MycoLab` + Widget)** | ✅ Bouwt & Test OK | 0 errors, **52/52 tests geslaagd** (laatst gecheckt 2026-12-08) |
| **Pi Server & Galaxy S6 WallPanel Pro** | ✅ Compleet & Live | `PiServer/bridge.py`, `kiosk_cockpit.py`, `kiosk_auth.py`, `PiServer/static/` |
| **Custom Mesh AI — Stap 1 (Pi Coordinator & Live Nodes)** | ✅ Gepusht (`3c831a7`) | `PiServer/mesh_coordinator.py` + `/api/mesh/*` node sync & ervaringslogger |
| **Custom Mesh AI — Stap 2 (Co-Pilot Fysica, CoreML Edge & Sovereign Pipeline)** | ✅ Live op Hardware (`dafb673`) | `GET /api/mesh/context`, live Co-Pilot prognoses & overeenkomstscore in `mesh_coordinator.py` + `bridge.py`; CoreML vault + `.utility` Edge AI worker in `MycoMeshAIComputeCoordinator.swift`; 3 nodes live online |
| **MycoAI Forge Studio (`MeshAITraining/forge_studio.py`)** | ✅ Gebouwd & Getest | Visuele dark-mode web werkbank (`http://127.0.0.1:8765`) + Finder launcher `Start_MycoAI_Forge.command` voor multi-AI micro-taken (`Gemini`, `ChatGPT`, `Claude`, `Grok`, `Ollama`), Guideline 1.4.3 check & 1-klik training |
| **Custom Mesh AI — Stap 3 (Autonoom MycoOS / Fase 2)** | 🟡 Verzamelt echte data | Ontgrendeling in HUD gekoppeld aan echte `ready_for_phase2` drempel (`>= 40` events, `>= 10` effectmetingen, `>= 88%` Co-Pilot overeenkomst) |
| **Website (`web/` & `docs/`)** | ✅ Gesynchroniseerd | `web/` & `docs/` gelijkgetrokken op `8ea2f02` |

---

## 2. Chronologische Tijdlijn (Gedaan vs. Nog Open)

### 2026-11-23 t/m 2026-11-28 — `v1.0.0-beta` → `ba55092`
- ✅ Core MycoLab iOS/macOS app, LiveKit Pi Server, Widgets, Onboarding en eerste DMG (`ba55092`).

### 2026-11-28 t/m 2026-12-08 — `v1.1.0` Release (`8ea2f02`, gepusht op GitHub)
- ✅ NFC Badges & Studio, iCloud Snapshot Backup Manager, Galaxy S6 WallPanel Pro Cleanroom Cockpit + Auth, UI-opschoning, `web/` → `docs/` sync, `CHANGELOG.md` (`v1.1.0` Rule-Engine Edition), `PROJECT_TIMELINE.md` en 3 build-fixes.

### 2026-12-08 — Custom Mesh AI Stap 1: Echte Pi-Mesh Coordinator (`3c831a7`, gepusht op GitHub)
- ✅ `PiServer/mesh_coordinator.py` + `PiServer/bridge.py` (`/api/mesh/register`, `/nodes`, `/history`, `/insights`, Galaxy S6 `KIOSK` auto-registratie).
- ✅ Camera-iPhone (Edge AI met thermische guard), Persoonlijke iPhone (standaard batterij-besparend `UIT`), Raspberry Pi 3B (Mainframe).

### 2026-12-08 — Custom Mesh AI Stap 2: Sovereign Co-Pilot Engine, CoreML Edge AI & Offline Trainingspipeline (`dafb673`)
- ✅ **Pi Co-Pilot Fysica & Vergelijkingsmotor (`PiServer/mesh_coordinator.py` + `bridge.py`)**:
  - Meet echte bevochtiger-/FAE-snelheden (`%/min`), natuurlijke kamerdrift (`%/uur`), en looptijd per cyclus.
  - Berekent live Co-Pilot prognoses (`compute_copilot_forecast`) via `GET /api/mesh/context` incl. `predicted_humidity_15m_pct`, aanbevolen mistduur en compacte LLM context-prompt.
  - Vergelijkt automatisch elke `Pi Autopilot` schakelactie met de Co-Pilot verwachting (`evaluate_rule_action`) en berekent `phase2_readiness_pct` & `avg_agreement_score_pct`.
- ✅ **iOS Edge AI & CoreML Model Kluis (`MycoLab/MycoMeshAIComputeCoordinator.swift`)**:
  - Draait compatibel op **iPhone 12 Pro Max (iOS 18.6, A14 Bionic, 6 GB RAM)** via native `CoreML` (`.cpuAndNeuralEngine`) zonder afhankelijkheid van iOS 26 `FoundationModels` of cloud API's.
  - `MycoMeshLocalModelVault` ondersteunt importeren & compileren van eigen `.mlpackage` / `.mlmodelc` / `.mlmodel` of `.gguf` modellen in `Application Support/MycoMeshModels/`.
  - `MycoEdgeAICoPilotEngine` voert elke 2 minuten (of handmatig via de HUD) op `.utility` achtergrondprioriteit en met thermische bescherming een analyse uit en post resultaten naar `POST /api/mesh/insights`.
  - Vernieuwde `MycoMeshClusterHUDView` met live Co-Pilot prognose, Fase 2 gereedheidsbalk, directe *"Voer Co-Pilot Analyse Nu Uit"* knop en *"Importeer Model"* workflow.
- ✅ **Sovereign Offline Trainingspipeline & MycoAI Forge Studio (`MeshAITraining/`)**:
  - `build_dataset.py` (verzamelt echte Pi `mesh_experiences.json` + culinaire/medicinale soorten + Forge-corpus + optionele lokale Ollama `qwen3.5:4b` teacher-distillatie, met geldige `MycoLab` User-Agent header voor live Pi sync).
  - `train_and_export.py` (traint numeriek klimaatmodel naar `chamber_weights.json` / `.mlpackage` en genereert 4-bit `mlx-lm` LoRA fine-tune script voor `Qwen2.5-0.5B-Instruct`).
  - `ai_task_forge.py` (**Multi-AI Task Forge**: micro-taken `T01`–`T08`, `L01`, `C01`–`C02` + vrije eigen taken, strenge Guideline 1.4.3 check & SHA-256 deduplicatie).
  - `forge_studio.py` + `Start_MycoAI_Forge.command` (**MycoAI Forge Studio**: visuele 1-klik web werkbank op `http://127.0.0.1:8765` zonder afhankelijkheden).
- ✅ **Geverifieerd**: iOS build OK (0 errors), **52/52 unit tests geslaagd**, Python `py_compile`, live Pi fetch & Forge Studio HTTP end-to-end tests geslaagd.

---

## 3. Openstaande Punten / Volgende Stappen (TODO)

- [x] **Raspberry Pi Live Bijgewerkt (`192.168.50.115:8088`)** & **2× iPhone Mesh Cluster Live Verbonden (`3 online nodes`)**.
- [x] **MycoAI Forge Studio Visuele Web Werkbank (`forge_studio.py` + `Start_MycoAI_Forge.command`)** gebouwd & getest.
- [ ] **Dataset Verrijken via MycoAI Forge Studio**:
  - Dubbelklik op `MeshAITraining/Start_MycoAI_Forge.command` en doorloop naar eigen tempo taken `T01`–`T08`, `L01` en `C01`–`C02` met gratis AI's (Gemini/ChatGPT/Claude/Grok) of lokale Ollama.
- [ ] **Optioneel: `.mlpackage` & `mlx-lm` LoRA Draaien op M1 Pro Mac**:
  - Installeer eenmalig `coremltools scikit-learn numpy` op de Mac en klik in de Forge Studio op *"Haal Live Pi Data op & Train Model"* om `MycoMeshCoPilot.mlpackage` te exporteren en te importeren op de Camera-iPhone.
- [ ] **Custom Mesh AI — Stap 3: Fase 2 Validatie**:
  - Zodra `ready_for_phase2 == true` op basis van echte tentdata en >=88% overeenkomst, gecontroleerde dynamische sturing door de Custom AI activeren binnen de Pi hardware-interlocks.
