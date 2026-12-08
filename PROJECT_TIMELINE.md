# MycoLab — Project Tijdlijn & Status Log

Dit bestand houdt doorlopend bij **wat er is gedaan**, **wat er lokaal klaarstaat (maar nog niet gepusht is)** en **wat er nog openstaat** — ook als chats verdwijnen, credits opraken of een ander AI-model/account het overneemt.

> **Laatst bijgewerkt:** 2026-12-08  
> **GitHub Remote (`origin/main`):** `https://github.com/BiomeCoreLabs/MycoLabs.git` (`3c831a7` voor Mesh Stap 1; Mesh Stap 2 lokaal afgerond en getest)

---

## 1. Huidige Status in één oogopslag

| Onderdeel | Status | Details |
| :--- | :--- | :--- |
| **iOS App (`MycoLab` + Widget)** | ✅ Bouwt & Test OK | 0 errors, **52/52 tests geslaagd** (laatst gecheckt 2026-12-08) |
| **Pi Server & Galaxy S6 WallPanel Pro** | ✅ Compleet & Syntax OK | `PiServer/bridge.py`, `kiosk_cockpit.py`, `kiosk_auth.py`, `PiServer/static/` |
| **Custom Mesh AI — Stap 1 (Pi Coordinator & Live Nodes)** | ✅ Gepusht (`3c831a7`) | `PiServer/mesh_coordinator.py` + `/api/mesh/*` node sync & ervaringslogger |
| **Custom Mesh AI — Stap 2 (Co-Pilot Fysica, CoreML Edge & Sovereign Pipeline)** | ✅ Gebouwd & Getest (Lokaal) | `GET /api/mesh/context`, live Co-Pilot prognoses & overeenkomstscore in `mesh_coordinator.py` + `bridge.py`; Apple Neural Engine (`CoreML`) model-kluis + `.utility` Edge AI worker in `MycoMeshAIComputeCoordinator.swift`; 100% offline trainingspipeline in `MeshAITraining/` |
| **Custom Mesh AI — Stap 3 (Autonoom MycoOS / Fase 2)** | 🟡 Klaar voor validatie op echte hardware | Ontgrendeling in HUD gekoppeld aan echte `ready_for_phase2` drempel (`>= 40` events, `>= 10` effectmetingen, `>= 88%` Co-Pilot overeenkomst) |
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

### 2026-12-08 — Custom Mesh AI Stap 2: Sovereign Co-Pilot Engine, CoreML Edge AI & Offline Trainingspipeline
- ✅ **Pi Co-Pilot Fysica & Vergelijkingsmotor (`PiServer/mesh_coordinator.py` + `bridge.py`)**:
  - Meet echte bevochtiger-/FAE-snelheden (`%/min`), natuurlijke kamerdrift (`%/uur`), en looptijd per cyclus.
  - Berekent live Co-Pilot prognoses (`compute_copilot_forecast`) via `GET /api/mesh/context` incl. `predicted_humidity_15m_pct`, aanbevolen mistduur en compacte LLM context-prompt.
  - Vergelijkt automatisch elke `Pi Autopilot` schakelactie met de Co-Pilot verwachting (`evaluate_rule_action`) en berekent `phase2_readiness_pct` & `avg_agreement_score_pct`.
- ✅ **iOS Edge AI & CoreML Model Kluis (`MycoLab/MycoMeshAIComputeCoordinator.swift`)**:
  - Draait compatibel op **iPhone 12 Pro Max (iOS 18.6, A14 Bionic, 6 GB RAM)** via native `CoreML` (`.cpuAndNeuralEngine`) zonder afhankelijkheid van iOS 26 `FoundationModels` of cloud API's.
  - `MycoMeshLocalModelVault` ondersteunt importeren & compileren van eigen `.mlpackage` / `.mlmodelc` / `.mlmodel` of `.gguf` modellen in `Application Support/MycoMeshModels/`.
  - `MycoEdgeAICoPilotEngine` voert elke 2 minuten (of handmatig via de HUD) op `.utility` achtergrondprioriteit en met thermische bescherming een analyse uit en post resultaten naar `POST /api/mesh/insights`.
  - Vernieuwde `MycoMeshClusterHUDView` met live Co-Pilot prognose, Fase 2 gereedheidsbalk, directe *"Voer Co-Pilot Analyse Nu Uit"* knop en *"Importeer Model"* workflow.
- ✅ **Sovereign Offline Trainingspipeline (`MeshAITraining/`)**:
  - `build_dataset.py` (verzamelt echte Pi `mesh_experiences.json` + culinaire/medicinale soorten + optionele lokale Ollama `qwen3.5:4b` teacher-distillatie).
  - `train_and_export.py` (traint numeriek klimaatmodel naar `chamber_weights.json` / `.mlpackage` en genereert 4-bit `mlx-lm` LoRA fine-tune script voor `Qwen2.5-0.5B-Instruct`).
  - `ai_task_forge.py` (**Multi-AI Task Forge**: genereert hapklare micro-taken op maat voor gratis AI-modellen zoals Gemini/ChatGPT/Claude/Grok of lokale Ollama `qwen3.5:4b`, filtert streng op Guideline 1.4.3 en dedupliceert alles automatisch naar `train.jsonl` & `eval.jsonl`).
- ✅ **Geverifieerd**: iOS build OK (0 errors), **52/52 unit tests geslaagd** (incl. 3 nieuwe Mesh Co-Pilot & CoreML Vault tests), Python `py_compile`, FastAPI `TestClient` smoke-test en `MeshAITraining` end-to-end test geslaagd.

---

## 3. Openstaande Punten / Volgende Stappen (TODO)

- [x] **Raspberry Pi Live Bijgewerkt (`192.168.50.115:8088`)**:
  - `PiServer/bridge.py` en `PiServer/mesh_coordinator.py` uitgerold op `Pi-Lab` (`mycolab-hub.service` actief, `/api/mesh/nodes` & `/api/mesh/context` live online; backup op `/mnt/pi-storage/backups/bridge.py.pre_mesh_20261209`).
- [x] **Echte Hardware Live & Verbonden (Pi + 2× iPhone)**:
  - `MycoLab` geïnstalleerd en gestart op zowel `Persoonlijke iPhone` (`192.168.50.204`, iOS 18.5) als `Kweekruimte Camera iPhone` (`192.168.50.14`, iOS 18.6.2). Live Mesh cluster actief (`3 online nodes`, `10 CPU cores`, `16 NPU cores`, `6.6 GB RAM`), eerste echte Edge Co-Pilot analyse gepost door Camera-iPhone naar Pi.
- [ ] **Optioneel: `.mlpackage` & `mlx-lm` LoRA Draaien op M1 Pro Mac**:
  - Installeer eenmalig `coremltools scikit-learn numpy` op de Mac, draai `MeshAITraining/build_dataset.py --pi-host <PI-IP>` + `train_and_export.py` en importeer `MycoMeshCoPilot.mlpackage` op de Camera-iPhone.
- [x] **Commit & Push Stap 2 naar `origin/main`** (`00584a5` & `0df0568`).
- [ ] **Custom Mesh AI — Stap 3: Fase 2 Validatie**:
  - Zodra `ready_for_phase2 == true` op basis van echte tentdata en >=88% overeenkomst, gecontroleerde dynamische sturing door de Custom AI activeren binnen de Pi hardware-interlocks.
