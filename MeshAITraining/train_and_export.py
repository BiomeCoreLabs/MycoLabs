#!/usr/bin/env python3
"""
MycoMesh Sovereign Model Trainer & Exporter (100% Lokaal op M1 Pro)
====================================================================
1. Traint een lichtgewicht, nauwkeurig numeriek klimaatmodel op `dataset/chamber_samples.csv`
   en exporteert `artifacts/chamber_weights.json` (+ `artifacts/MycoMeshCoPilot.mlpackage`
   wanneer `coremltools` & `scikit-learn` aanwezig zijn) dat direct op de A14 Neural Engine draait.
2. Genereert een kant-en-klaar `artifacts/run_mlx_lora.sh` script voor 4-bit `mlx-lm` LoRA
   fine-tuning van Qwen2.5-0.5B-Instruct / Qwen3.5-0.8B.
"""

import argparse
import csv
import json
import os
from typing import List, Tuple

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
DATASET_CSV = os.path.join(BASE_DIR, "dataset", "chamber_samples.csv")
ARTIFACTS_DIR = os.path.join(BASE_DIR, "artifacts")


def load_training_matrix(csv_path: str) -> Tuple[List[List[float]], List[float]]:
    if not os.path.exists(csv_path):
        raise FileNotFoundError(f"{csv_path} niet gevonden. Draai eerst: python3 MeshAITraining/build_dataset.py")

    X: List[List[float]] = []
    y: List[float] = []
    with open(csv_path, "r", encoding="utf-8") as f:
        reader = csv.DictReader(f)
        for row in reader:
            X.append([
                float(row["humidity_pct"]),
                float(row["temp_c"]),
                float(row["target_humidity_pct"]),
                float(row["humidifier_rate_pct_per_min"]),
                float(row["fae_rate_pct_per_min"]),
            ])
            y.append(float(row["predicted_delta_pct"]))
    return X, y


def fit_ridge_pure_python(X: List[List[float]], y: List[float], l2: float = 1e-2) -> Tuple[List[float], float]:
    """Fits Ridge regression using pure Python Gauss-Jordan elimination (zero external deps)."""
    n = len(X)
    d = len(X[0])
    Xa = [row + [1.0] for row in X]
    m = d + 1

    A = [[0.0] * m for _ in range(m)]
    b = [0.0] * m
    for i in range(n):
        xi = Xa[i]
        yi = y[i]
        for r in range(m):
            b[r] += xi[r] * yi
            for c in range(m):
                A[r][c] += xi[r] * xi[c]
    for r in range(d):
        A[r][r] += l2

    for col in range(m):
        piv = max(range(col, m), key=lambda r: abs(A[r][col]))
        A[col], A[piv] = A[piv], A[col]
        b[col], b[piv] = b[piv], b[col]
        denom = A[col][col] if abs(A[col][col]) > 1e-9 else 1e-9
        for c in range(col, m):
            A[col][c] /= denom
        b[col] /= denom
        for r in range(m):
            if r != col:
                factor = A[r][col]
                for c in range(col, m):
                    A[r][c] -= factor * A[col][c]
                b[r] -= factor * b[col]

    return [round(v, 6) for v in b[:d]], round(b[d], 6)


def evaluate_mae(X: List[List[float]], y: List[float], weights: List[float], bias: float) -> float:
    errs = [abs((sum(w * x for w, x in zip(weights, row)) + bias) - target) for row, target in zip(X, y)]
    return round(sum(errs) / max(1, len(errs)), 4)


def export_coreml_if_available(weights: List[float], bias: float, out_dir: str) -> bool:
    try:
        import coremltools as ct
        from sklearn.linear_model import Ridge
        import numpy as np
    except Exception:
        print("[CoreML] `coremltools`/`scikit-learn` niet geïnstalleerd in deze Python-omgeving (optioneel: `pip3 install coremltools scikit-learn numpy`).")
        print("[CoreML] JSON-gewichten zijn opgeslagen; installeer coremltools om direct `.mlpackage` te exporteren.")
        return False

    feature_names = [
        "humidity_pct",
        "temp_c",
        "target_humidity_pct",
        "humidifier_rate_pct_per_min",
        "fae_rate_pct_per_min",
    ]
    try:
        reg = Ridge(alpha=0.01)
        reg.coef_ = np.array(weights, dtype=np.float64)
        reg.intercept_ = np.float64(bias)
        mlmodel = ct.converters.sklearn.convert(
            reg,
            input_features=feature_names,
            output_feature_names="predicted_delta_pct",
        )
        mlmodel.author = "MycoLab Sovereign Edge Pipeline"
        mlmodel.short_description = "Predicts chamber relative humidity delta (%) per humidifier cycle on A14 Neural Engine."
        out_path = os.path.join(out_dir, "MycoMeshCoPilot.mlpackage")
        mlmodel.save(out_path)
        print(f"[CoreML] Opgeslagen: {out_path}")
        return True
    except Exception as e:
        print(f"[CoreML] Kon scikit-learn -> CoreML conversie niet voltooien: {e}")
        return False


def write_mlx_lora_script(out_dir: str, base_model: str):
    script_path = os.path.join(out_dir, "run_mlx_lora.sh")
    dataset_dir = os.path.join(BASE_DIR, "dataset")
    adapter_dir = os.path.join(out_dir, "mlx_adapters")
    fused_dir = os.path.join(out_dir, "mycolab_sovereign_0.5b")

    content = f"""#!/usr/bin/env bash
set -euo pipefail

# 100% Lokaal LoRA Fine-Tune Script voor Apple Silicon (M1 Pro)
# Compact 4-bit Student Model (~380MB, past ruim binnen 6GB RAM van iPhone 12 Pro Max):
BASE_MODEL="{base_model}"

python3 -m mlx_lm.lora \\
  --model "$BASE_MODEL" \\
  --train \\
  --data "{dataset_dir}" \\
  --iters 200 \\
  --batch-size 2 \\
  --learning-rate 1e-4 \\
  --lora-layers 8 \\
  --adapter-path "{adapter_dir}"

python3 -m mlx_lm.fuse \\
  --model "$BASE_MODEL" \\
  --adapter-path "{adapter_dir}" \\
  --save-path "{fused_dir}" \\
  --de-quantize

echo "Sovereign model klaar in: {fused_dir}"
"""
    with open(script_path, "w", encoding="utf-8") as f:
        f.write(content)
    os.chmod(script_path, 0o755)
    print(f"[MLX-LoRA] Script gegenereerd: {script_path}")


def main():
    parser = argparse.ArgumentParser(description="Train Sovereign MycoMesh Chamber & Co-Pilot Model")
    parser.add_argument("--csv", default=DATASET_CSV)
    parser.add_argument("--mlx-model", default="mlx-community/Qwen2.5-0.5B-Instruct-4bit")
    parser.add_argument("--export-mlx-script", action="store_true")
    args = parser.parse_args()

    os.makedirs(ARTIFACTS_DIR, exist_ok=True)
    X, y = load_training_matrix(args.csv)
    weights, bias = fit_ridge_pure_python(X, y)
    mae = evaluate_mae(X, y, weights, bias)

    weights_payload = {
        "model_name": "MycoMeshChamberPredictor-v1",
        "features": [
            "humidity_pct",
            "temp_c",
            "target_humidity_pct",
            "humidifier_rate_pct_per_min",
            "fae_rate_pct_per_min",
        ],
        "weights": weights,
        "bias": bias,
        "training_samples": len(X),
        "mae_pct": mae,
    }
    weights_path = os.path.join(ARTIFACTS_DIR, "chamber_weights.json")
    with open(weights_path, "w", encoding="utf-8") as f:
        json.dump(weights_payload, f, indent=2)

    print(f"[Trainer] Getraind op {len(X)} samples | MAE = {mae}% RV | Opgeslagen -> {weights_path}")
    export_coreml_if_available(weights, bias, ARTIFACTS_DIR)
    if args.export_mlx_script or not os.path.exists(os.path.join(ARTIFACTS_DIR, "run_mlx_lora.sh")):
        write_mlx_lora_script(ARTIFACTS_DIR, args.mlx_model)


if __name__ == "__main__":
    main()
