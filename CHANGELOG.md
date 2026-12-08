# 📋 MycoLabs — Official Release Changelog

All official releases and updates for **MycoLabs Smart Mycology OS** documented according to [Semantic Versioning](https://semver.org/).

---

## [v1.1.0] — Rule-Engine Edition, WallPanel Kiosk, NFC Studio & Mesh AI Foundation *(Current Release)*

> **Automation Architecture Note:** Climate and relay automation in **v1.1.0** operates on the **Deterministic Rule Engine (Phase 1 Co-Pilot)** — target setpoints, hysteresis, mist-settling lockouts, pre/post-FAE safety interlocks, and day/night schedules keep physical hardware safe 24/7. The **Custom Distributed Mesh LLM** (Raspberry Pi mainframe coordinating pooled Apple Silicon / device compute, with Phase 2 autonomous control) is on the roadmap for the next major phase.

### 1. ⚙️ Deterministic Rule Engine & Safety Interlocks (Phase 1 Co-Pilot)
- **24/7 Rule-Driven Climate Control**: Reliable target-based control with hysteresis, mist-settling lockouts, sequential FAE exhaust recovery, and day/night climate schedules across iOS, Widgets, and the Raspberry Pi bridge (`PiServer/bridge.py`).
- **Mesh AI Foundation & Per-Device Compute Toggle (Beta UI)**: Added `MycoMeshAIComputeCoordinator` and `MycoMeshClusterHUDView` laying the groundwork for Raspberry Pi + Apple Silicon distributed compute with a per-device toggle to opt phones/devices out of compute tasks to preserve battery.

### 2. 🖥️ Galaxy S6 / WallPanel Pro Cleanroom Kiosk & Auth (`PiServer/`)
- **4-Page Swipeable AMOLED Cleanroom Cockpit**: Dedicated low-power landscape/cleanroom UI (`PiServer/kiosk_cockpit.py` + `PiServer/static/`) with live telemetry, schedule/boost countdowns, LiveKit grow cam view, and deep AMOLED sleep mode.
- **Session & NFC Authentication**: PBKDF2-HMAC-SHA256 login, rate-limiting, HttpOnly cookies, and NFC badge tap access (`PiServer/kiosk_auth.py`).

### 3. 🏷️ NFC Badges & Studio ("NFC Tools"-Style)
- **Read, Write & Program Cleanroom Tags**: `MycoNFCManager` and `MycoLabNFCBadgeViews` support reading/writing NDEF tags, Wi-Fi provisioning records, Pi tap URIs, and quick lab-badge HUD actions.

### 4. ☁️ iCloud & Cross-Device Snapshot Backup Manager
- **1-Click Snapshot & Restore**: Added `MycoCloudBackupManagerView` (`MycoCloudBackupManagerSheet`) and snapshot management in `MycoStore` to create, inspect, restore, or merge backups across iPhone, iPad, and Mac.

### 5. 🎨 UI Polish, Batch Shelf Locations & Web Workstation (`web/` & `docs/`)
- **Cleaner Lab & Dashboard Views**: Streamlined `ModernDashboardView`, `ModernToolsAndPresetsTabView`, `ClassicLabViews`, `MycoSettingsSubmenuViews`, `TuyaSmartLabHubViews`, and `MycoLabWidget`, plus `shelfLocation` support on batches and expanded NL/EN localization.
- **BiomeCore Labs Portal & Web Workstation**: Updated `web/` and `docs/` with the BiomeCore Labs overview (`index.html`) and interactive MacBook workstation simulator (`app.html`).

---

## [v1.0.0-beta] — Official Public Beta Release
### 🍄 Welcome to MycoLabs: The Sovereign Smart Mycology Studio

#### 1. 🌐 Fully Interactive Web App Simulator
- **Test Directly Online**: Experience MycoLabs directly in your browser at [`https://biomecorelabs.github.io/MycoLabs`](https://biomecorelabs.github.io/MycoLabs) without installing software.
- **Dynamic Microclimate Simulator**: Drag live temperature and relative humidity sliders to witness real-time psychrometric VPD calculations and dynamic alert boundaries.
- **Interactive Actuator Quick Dock**: Toggle simulated ultrasonic humidifiers, FAE ventilation fans, and 6500K LED lighting with live status telemetry.
- **Genetics Lineage Explorer**: Browse ancestral culture paths (Spore -> LC -> Agar P1/P2) and simulate adding custom strains.
- **Hands-Free Cleanroom Voice Console**: Test spoken voice commands with immediate local AI intent recognition and simulated actuator responses.

#### 2. 🎛️ Maximum Cultivator Freedom & Modular Architecture
- **Hardware-Agnostic Engine**: Total freedom in hardware selection. Integrates with Tuya local LAN sockets, MQTT, Home Assistant, ESP32, Raspberry Pi, or **100% manual logging** without buying any IoT hardware.
- **Zero Rigid Specifications**: No hardcoded tent dimensions or mandatory hardware models; users configure their own setpoints, alarms, and custom cultivation styles.
- **Every Setup Supported**: Built for monotubs, shoeboxes, Martha cabinets, grow rooms, laminar flow hoods, and fruiting bags.

#### 3. 🧮 Precision Mycology Calculators Suite
- **CVG Substrate Scaler**: Scalable field-capacity calculations for Coco Coir, Vermiculite, and Gypsum ($CaSO_4$) with exact boiling water measurements.
- **Biological Efficiency (BE%) & Yield**: Precision tracking of fresh harvest weight vs dry grain spawn and automated moisture loss computation.
- **Master's Mix & Agar Formulas**: Scalable 50/50 hardwood sawdust and MEA/PDYA media preparation ratios.

#### 4. 📹 24/7 WebRTC Chamber Camera & Growth Timelapse
- **Low-Latency Camera Node**: Turn any old iPhone, iPad, or Mac into a dedicated chamber camera over encrypted WebRTC or local P2P.
- **Automated Timelapse Engine**: Scheduled growth captures across multi-day flushes with direct export to the Apple Photos library.

#### 5. 🛡️ Sovereign Security & Local-First Privacy
- **100% Local-First**: No mandatory user accounts, zero telemetry, no third-party analytics, and zero cloud dependency.
- **Decoy Vault Protection**: Face ID / Touch ID biometric lock with secondary decoy passcode support.
- **Clean Git Repository**: Strict exclusion rules safeguarding all developer signing certificates, private keys, and local provisioning files.
