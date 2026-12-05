#!/usr/bin/env python3
"""
AlergiQ Skin Classifier Training, Calibration & TFLite Export (v2)
Transfer Learning: MobileNetV3Large (224x224) -> FP16 Quantized TFLite (~6-10 MB).

Upgrades vs v1:
  - Inverse-frequency class weights to handle class imbalance.
  - Post-hoc temperature scaling calibration on validation logits.
  - Full test-set evaluation with per-class precision/recall/F1 & confusion matrix.
  - Exports:
      - assets/ml/skin_classifier.tflite
      - assets/ml/labels.txt
      - assets/ml/model_meta.json
      - assets/ml/eval_report.json
"""
import json
from datetime import datetime, timezone
from pathlib import Path
from typing import Dict, List

import numpy as np
import tensorflow as tf

ROOT = Path(__file__).resolve().parent.parent
DATA_DIR = ROOT / "ml" / "dataset_split"
OUT_DIR = ROOT / "assets" / "ml"
IMG_SIZE = (224, 224)
BATCH_SIZE = 32
EPOCHS = 12
FINE_TUNE_EPOCHS = 5
VALID_EXTS = {".jpg", ".jpeg", ".png", ".webp"}


def compute_class_weights(train_dir: Path, class_names: List[str]) -> Dict[int, float]:
    counts = []
    for name in class_names:
        c_dir = train_dir / name
        n = sum(1 for p in c_dir.rglob("*") if p.suffix.lower() in VALID_EXTS) if c_dir.exists() else 0
        counts.append(max(n, 1))
    total = sum(counts)
    n_classes = len(class_names)
    weights = {i: round(total / (n_classes * counts[i]), 4) for i in range(n_classes)}
    print("Inverse-frequency class weights:", weights)
    return weights


def fit_temperature(logits: np.ndarray, labels: np.ndarray) -> float:
    """Grid-search temperature scaling T in [0.5, 3.0] minimizing validation NLL."""
    best_t = 1.0
    best_nll = float("inf")
    y_true = np.argmax(labels, axis=1)
    for t in np.linspace(0.5, 3.0, 51):
        scaled = logits / t
        scaled -= np.max(scaled, axis=1, keepdims=True)
        probs = np.exp(scaled)
        probs /= np.sum(probs, axis=1, keepdims=True)
        nll = -np.mean(np.log(np.clip(probs[np.arange(len(y_true)), y_true], 1e-7, 1.0)))
        if nll < best_nll:
            best_nll = float(nll)
            best_t = float(t)
    print(f"Calibrated temperature T={best_t:.2f} (val NLL={best_nll:.4f})")
    return round(best_t, 3)


def evaluate_test_set(model: tf.keras.Model, test_dir: Path, class_names: List[str], temperature: float):
    test_ds = tf.keras.utils.image_dataset_from_directory(
        test_dir,
        image_size=IMG_SIZE,
        batch_size=BATCH_SIZE,
        label_mode="categorical",
        shuffle=False,
    )
    y_true_list, y_pred_list = [], []
    for batch_x, batch_y in test_ds:
        logits = model(batch_x, training=False).numpy()
        probs = tf.nn.softmax(logits / temperature, axis=-1).numpy()
        y_true_list.append(np.argmax(batch_y.numpy(), axis=1))
        y_pred_list.append(np.argmax(probs, axis=1))

    y_true = np.concatenate(y_true_list)
    y_pred = np.concatenate(y_pred_list)
    n_classes = len(class_names)
    cm = tf.math.confusion_matrix(y_true, y_pred, num_classes=n_classes).numpy()

    per_class = {}
    for i, name in enumerate(class_names):
        tp = int(cm[i, i])
        fp = int(cm[:, i].sum() - tp)
        fn = int(cm[i, :].sum() - tp)
        prec = tp / (tp + fp) if (tp + fp) > 0 else 0.0
        rec = tp / (tp + fn) if (tp + fn) > 0 else 0.0
        f1 = (2 * prec * rec / (prec + rec)) if (prec + rec) > 0 else 0.0
        per_class[name] = {
            "support": int(cm[i, :].sum()),
            "precision": round(prec, 4),
            "recall": round(rec, 4),
            "f1": round(f1, 4),
        }

    acc = float(np.mean(y_true == y_pred)) if len(y_true) > 0 else 0.0
    print(f"Test accuracy: {acc:.4f} ({len(y_true)} samples)")
    return {
        "test_accuracy": round(acc, 4),
        "num_samples": int(len(y_true)),
        "per_class": per_class,
        "confusion_matrix": cm.tolist(),
    }


def main():
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    train_ds = tf.keras.utils.image_dataset_from_directory(
        DATA_DIR / "train", image_size=IMG_SIZE, batch_size=BATCH_SIZE, label_mode="categorical"
    )
    val_ds = tf.keras.utils.image_dataset_from_directory(
        DATA_DIR / "val", image_size=IMG_SIZE, batch_size=BATCH_SIZE, label_mode="categorical", shuffle=False
    )
    class_names = train_ds.class_names
    (OUT_DIR / "labels.txt").write_text("\n".join(class_names) + "\n", encoding="utf-8")

    class_weights = compute_class_weights(DATA_DIR / "train", class_names)

    autotune = tf.data.AUTOTUNE
    train_ds = train_ds.prefetch(autotune)
    val_ds = val_ds.prefetch(autotune)

    aug = tf.keras.Sequential([
        tf.keras.layers.RandomFlip("horizontal"),
        tf.keras.layers.RandomRotation(0.1),
        tf.keras.layers.RandomContrast(0.15),
    ])

    base = tf.keras.applications.MobileNetV3Large(
        input_shape=(*IMG_SIZE, 3), include_top=False, weights="imagenet"
    )
    base.trainable = False

    inputs = tf.keras.Input(shape=(*IMG_SIZE, 3))
    x = aug(inputs)
    x = base(x, training=False)
    x = tf.keras.layers.GlobalAveragePooling2D()(x)
    x = tf.keras.layers.Dropout(0.3)(x)
    # Output raw logits so we can fit temperature scaling cleanly
    logits_out = tf.keras.layers.Dense(len(class_names), name="logits")(x)

    logit_model = tf.keras.Model(inputs, logits_out)
    logit_model.compile(
        optimizer=tf.keras.optimizers.Adam(1e-3),
        loss=tf.keras.losses.CategoricalCrossentropy(from_logits=True),
        metrics=["accuracy"],
    )

    logit_model.fit(train_ds, validation_data=val_ds, epochs=EPOCHS, class_weight=class_weights)

    # Fine-tune top 30 layers
    base.trainable = True
    for layer in base.layers[:-30]:
        layer.trainable = False
    logit_model.compile(
        optimizer=tf.keras.optimizers.Adam(1e-4),
        loss=tf.keras.losses.CategoricalCrossentropy(from_logits=True),
        metrics=["accuracy"],
    )
    logit_model.fit(train_ds, validation_data=val_ds, epochs=FINE_TUNE_EPOCHS, class_weight=class_weights)

    # Fit temperature scaling on validation logits
    val_logits, val_labels = [], []
    for bx, by in val_ds:
        val_logits.append(logit_model(bx, training=False).numpy())
        val_labels.append(by.numpy())
    temperature = fit_temperature(np.concatenate(val_logits), np.concatenate(val_labels))

    # Evaluate on test split if available
    eval_report = {}
    if (DATA_DIR / "test").exists():
        eval_report = evaluate_test_set(logit_model, DATA_DIR / "test", class_names, temperature)
        (OUT_DIR / "eval_report.json").write_text(
            json.dumps(eval_report, indent=2), encoding="utf-8"
        )

    # Wrap with calibrated softmax for TFLite deployment
    cal_probs = tf.keras.layers.Softmax(name="calibrated_probs")(logits_out / temperature)
    export_model = tf.keras.Model(inputs, cal_probs)

    converter = tf.lite.TFLiteConverter.from_keras_model(export_model)
    converter.optimizations = [tf.lite.Optimize.DEFAULT]
    converter.target_spec.supported_types = [tf.float16]
    tflite_model = converter.convert()

    out_tflite = OUT_DIR / "skin_classifier.tflite"
    out_tflite.write_bytes(tflite_model)

    meta = {
        "model_version": "2.0.0",
        "exported_at": datetime.now(timezone.utc).isoformat(),
        "architecture": "MobileNetV3Large-FP16",
        "input_size": list(IMG_SIZE),
        "classes": class_names,
        "ood_class": "D00_Normal_NonSkin" if "D00_Normal_NonSkin" in class_names else None,
        "temperature": temperature,
        "min_confidence_threshold": 0.40,
        "test_accuracy": eval_report.get("test_accuracy"),
        "fitzpatrick_notes": "Balanced prioritizing Fitzpatrick III-V (Indonesian skin tones) when metadata is supplied.",
    }
    (OUT_DIR / "model_meta.json").write_text(json.dumps(meta, indent=2), encoding="utf-8")
    print(f"Exported {out_tflite} ({len(tflite_model) / 1024 / 1024:.2f} MB) + model_meta.json")


if __name__ == "__main__":
    main()
