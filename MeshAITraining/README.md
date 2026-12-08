# MycoMesh Sovereign AI Training Pipeline (100% Lokaal)

Deze map bevat de volledige **offline, zelf-gehoste trainingspipeline** + de **visuele MycoAI Forge Studio** voor het bouwen en verfijnen van het eigen **MycoLab AI-model** op jouw MacBook (M1 Pro, 16 GB RAM).

- **Geen cloud-verplichting, geen API-keys nodig, geen Terminal-stress**
- **Volledig gericht op culinaire en medicinale teelt** (*Pleurotus ostreatus*, *Hericium erinaceus*, *Lentinula edodes*, *Ganoderma lucidum*) — strikt App Store Guideline 1.4.3 compliant
- **Hardware-respecterend**: de MacBook traint alleen wanneer jij op de knop drukt; de **Raspberry Pi 3B** (Mainframe) en **Camera iPhone** (Edge AI) draaien het 24/7 in de kweekruimte.

---

## ⭐ Snelste Start: Visuele MycoAI Forge Studio (`Start_MycoAI_Forge.command`)

Dubbelklik in Finder op **`MeshAITraining/Start_MycoAI_Forge.command`** (of start via Terminal: `python3 MeshAITraining/forge_studio.py`).
De studio opent vanzelf in je browser op **`http://127.0.0.1:8765`** met:
1. **Live statusbalk**: ziet direct of je Raspberry Pi (`192.168.50.115`) en lokale Ollama (`qwen3.5:4b`) online zijn.
2. **Micro-Taken Backlog (`T01`–`T08`, `L01`, `C01`–`C02`) + Vrij Onderwerp**: kies een kant-en-klare deeltaak of typ elk eigen onderwerp.
3. **1-klik Prompt Kopiëren / Open AI / Lokale Ollama**: deel de taak uit aan gratis chat-AI's (Gemini, ChatGPT, Claude, Grok) of laat Ollama hem zelf direct oplossen.
4. **Valideer & Voeg Toe**: plakt AI-output terug, checkt automatisch JSON-schema, App Store Guideline 1.4.3 veiligheid en ontdubbelt alles naar `dataset/train.jsonl`, `dataset/eval.jsonl` en `forge/extensions/`.
5. **1-klik Model Trainen**: haalt live data op van je Pi, voegt alle verzamelde Forge-kennis samen (zonder overschrijven) en traint `artifacts/chamber_weights.json` + `.mlpackage` + `run_mlx_lora.sh`.

---

## Overzicht van de Tools in deze Map

### 1. Trainingsdata samenstellen (`build_dataset.py`)
Combineert echte tent-metingen (`PiServer/mesh_experiences.json` of live `http://192.168.50.115:8088/api/mesh/history`) met culinaire/medicinale klimaatscenario's, jouw verzamelde Forge-corpus (`dataset/forge_corpus.jsonl`) en optionele lokale **Ollama `qwen3.5:4b`** teacher-distillatie:

```bash
python3 MeshAITraining/build_dataset.py --pi-host 192.168.50.115
```

### 2. CoreML Chamber Model & Sovereign LLM Export (`train_and_export.py`)

#### Pad A — CoreML Neural Engine Predictor (`.mlpackage`, draait direct op iOS 18 iPhone 12 Pro Max)
```bash
pip3 install coremltools scikit-learn numpy
python3 MeshAITraining/train_and_export.py
```
Importeer `MeshAITraining/artifacts/MycoMeshCoPilot.mlpackage` vervolgens in de iPhone app via **MycoMesh AI Cluster → Sovereign Lokaal Model → Importeer Model**.

#### Pad B — Sovereign 0.5B / 0.8B LLM LoRA Fine-Tune (`mlx-lm`, optioneel)
```bash
pip3 install mlx-lm
python3 MeshAITraining/train_and_export.py --export-mlx-script
bash MeshAITraining/artifacts/run_mlx_lora.sh
```

### 3. Terminal CLI alternatief (`ai_task_forge.py`)
```bash
python3 MeshAITraining/ai_task_forge.py status
python3 MeshAITraining/ai_task_forge.py next --ai gemini --copy
python3 MeshAITraining/ai_task_forge.py ingest --from-clipboard
python3 MeshAITraining/ai_task_forge.py run-ollama --model qwen3.5:4b
```
