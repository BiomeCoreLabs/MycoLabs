# MycoMesh Sovereign AI Training Pipeline (100% Lokaal)

Deze map bevat de volledige **offline, zelf-gehoste trainingspipeline** voor het bouwen en verfijnen van het eigen **MycoLab AI-model** op jouw MacBook (M1 Pro, 16 GB RAM).

- **Geen cloud API's, geen credits, geen derde partijen**
- **Volledig gericht op culinaire en medicinale teelt** (*Pleurotus ostreatus*, *Hericium erinaceus*, *Lentinula edodes*, *Ganoderma lucidum*)
- **Hardware-respecterend**: de MacBook traint alleen periodiek; de **Raspberry Pi 3B** (Mainframe) en **Camera iPhone** (Edge AI) draaien het 24/7 in de kweekruimte.

---

## Stappenplan (Offline op MacBook)

### 1. Trainingsdata samenstellen (`build_dataset.py`)
Combineert echte tent-metingen (`PiServer/mesh_experiences.json` of live vanaf `http://<pi-ip>:8088/api/mesh/history`) met culinaire/medicinale klimaatscenario's en (optioneel) lokale **Ollama `qwen3.5:4b`** teacher-distillatie:

```bash
# Basis (100% offline met echte Pi-logs + deterministische expert-voorbeelden)
python3 MeshAITraining/build_dataset.py

# Live data rechtstreeks van de Raspberry Pi ophalen:
python3 MeshAITraining/build_dataset.py --pi-host 192.168.50.115

# Extra Q&A paren genereren via je lokaal gecachete Ollama Teacher (qwen3.5:4b):
python3 MeshAITraining/build_dataset.py --use-ollama-teacher --ollama-model qwen3.5:4b
```

Output in `MeshAITraining/dataset/`:
- `chamber_samples.csv` — numerieke fysica-dataset (RV, temp, VPD, bevochtiger-/FAE-delta's)
- `train.jsonl` & `valid.jsonl` — ChatML instruction-tuning paren voor `mlx-lm` LoRA

### 2. CoreML Chamber Model & Sovereign LLM Export (`train_and_export.py`)

#### Pad A — CoreML Neural Engine Predictor (`.mlpackage`, draait direct op iOS 18 iPhone 12 Pro Max)
```bash
# Installeer optioneel eenmalig op de Mac:
pip3 install coremltools scikit-learn numpy

# Train & exporteer MycoMeshCoPilot.mlpackage op jouw eigen tentdata:
python3 MeshAITraining/train_and_export.py
```
Importeer `MeshAITraining/artifacts/MycoMeshCoPilot.mlpackage` vervolgens in de iPhone app via **MycoMesh AI Cluster → Sovereign Lokaal Model → Importeer Model**. De Camera-iPhone compileert hem automatisch op de **Apple Neural Engine**!

#### Pad B — Sovereign 0.5B / 0.8B LLM LoRA Fine-Tune (`mlx-lm`, optioneel)
```bash
pip3 install mlx-lm
python3 MeshAITraining/train_and_export.py --export-mlx-script
bash MeshAITraining/artifacts/run_mlx_lora.sh
```
Dit fine-tunet een compact 4-bit model (`Qwen/Qwen2.5-0.5B-Instruct`, ~380 MB) speciaal voor de 6 GB RAM van je iPhone 12 Pro Max.

### 0. Multi-AI Task Forge (`ai_task_forge.py`) — Gratis AI Micro-Taken Samenvoegen
Wil je stukje bij beetje je eigen dataset en AI uitbreiden met gratis chats (Gemini, ChatGPT, Claude, Grok) of je lokale Ollama (`qwen3.5:4b`)?

```bash
# 1. Bekijk voortgang en volgende openstaande taak
python3 MeshAITraining/ai_task_forge.py status

# 2. Genereer de volgende hapklare prompt en kopieer direct naar je klembord
python3 MeshAITraining/ai_task_forge.py next --ai claude --copy

# 3. Plak het antwoord uit de gratis AI terug in je dataset (met 1.4.3 filter & deduplicatie)
python3 MeshAITraining/ai_task_forge.py ingest --from-clipboard

# OF laat jouw lokale Ollama (qwen3.5:4b) direct de taak volautomatisch draaien:
python3 MeshAITraining/ai_task_forge.py run-ollama --model qwen3.5:4b
```
