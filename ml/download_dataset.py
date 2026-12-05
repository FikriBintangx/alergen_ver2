#!/usr/bin/env python3
"""
AlergiQ Skin Image Dataset Collector & Organizer (v2)
Downloads DermNet from Kaggle (shubhamgoel27/dermnet) and/or organizes curated
local folders (e.g., Fitzpatrick17k / SD-198 / normal skin OOD) into 11 AlergiQ
classes (10 core skin conditions + D00_Normal_NonSkin OOD rejection class).

Key fixes vs v1:
  - D17_Dermatitis_Seboroik no longer maps to "Seborrheic Keratoses" (benign tumors).
  - D20_Rosacea and D23_Jerawat_Acne are strictly separated via folder/filename filters.
  - D22_Skabies and D26_Herpes_Zoster filter out unrelated bites/STDs/HPV.
  - Adds D00_Normal_NonSkin OOD rejection class.
  - Tracks Fitzpatrick III-V skin-tone counts (critical for Indonesian users)
    when --fitzpatrick-csv metadata is provided.

Usage:
  pip install kaggle pillow
  python3 ml/download_dataset.py --download
  python3 ml/download_dataset.py --fitzpatrick-csv ml/fitzpatrick17k.csv
  python3 ml/download_dataset.py --check
"""
import argparse
import csv
import hashlib
import random
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Dict, List, Optional, Tuple

ROOT = Path(__file__).resolve().parent.parent
ML_DIR = ROOT / "ml"
RAW_DIR = ML_DIR / "raw_dermnet"
CURATED_DIR = ML_DIR / "raw_curated"  # Optional: Fitzpatrick17k / normal skin
OUT_DIR = ML_DIR / "dataset_split"
SUMMARY_CSV = ML_DIR / "dataset_summary.csv"

# Mapping source folder names -> 11 AlergiQ Classes (10 conditions + OOD)
CLASS_MAP: Dict[str, List[str]] = {
    "D00_Normal_NonSkin": [
        "Normal Skin",
        "D00_Normal_NonSkin",
        "Non_Skin",
    ],
    "D01_Dermatitis_Kontak": [
        "Poison Ivy Photos and other Contact Dermatitis",
        "Contact Dermatitis",
        "D01_Dermatitis_Kontak",
    ],
    "D03_Dermatitis_Atopik": [
        "Eczema Photos",
        "Atopic Dermatitis Photos",
        "D03_Dermatitis_Atopik",
    ],
    "D04_Urtikaria_Biduran": [
        "Urticaria Hives",
        "D04_Urtikaria_Biduran",
    ],
    "D17_Dermatitis_Seboroik": [
        # Fixed: NEVER map to "Seborrheic Keratoses and other Benign Tumors"
        "Seborrheic Dermatitis",
        "D17_Dermatitis_Seboroik",
    ],
    "D20_Rosacea": [
        "Rosacea",
        "Acne and Rosacea Photos",
        "D20_Rosacea",
    ],
    "D21_Tinea_Jamur": [
        "Tinea Ringworm Candidiasis and other Fungal Infections",
        "Tinea",
        "D21_Tinea_Jamur",
    ],
    "D22_Skabies": [
        "Scabies",
        "Scabies Lyme Disease and other Infestations and Bites",
        "D22_Skabies",
    ],
    "D23_Jerawat_Acne": [
        "Acne",
        "Acne and Rosacea Photos",
        "D23_Jerawat_Acne",
    ],
    "D24_Psoriasis": [
        "Psoriasis",
        "Psoriasis pictures Lichen Planus and related diseases",
        "D24_Psoriasis",
    ],
    "D26_Herpes_Zoster": [
        "Herpes Zoster",
        "Herpes HPV and other STDs Photos",
        "D26_Herpes_Zoster",
    ],
}

# Filename keyword filters (include_any, exclude_any) applied when pulling from
# mixed DermNet folders so classes never collide or absorb unrelated diseases.
CLASS_FILTERS: Dict[str, Tuple[List[str], List[str]]] = {
    "D20_Rosacea": (["rosacea", "rhinophyma", "perioral"], ["acne", "comedo", "keloid"]),
    "D23_Jerawat_Acne": (["acne", "comedo", "pustul", "cystic"], ["rosacea", "rhinophyma"]),
    "D22_Skabies": (["scabies", "skabies", "mite", "burrow"], ["lyme", "tick", "spider", "louse", "pedicul"]),
    "D24_Psoriasis": (["psoriasis", "plaque"], ["lichen", "pityriasis"]),
    "D26_Herpes_Zoster": (["zoster", "shingles", "varicella"], ["hpv", "wart", "syphilis", "molluscum", "genital"]),
}

CLASS_NOTES: Dict[str, str] = {
    "D00_Normal_NonSkin": "OOD rejection class: populate ml/raw_curated/D00_Normal_NonSkin with healthy skin (Fitzpatrick III-V) & non-skin photos.",
    "D17_Dermatitis_Seboroik": "Source from Fitzpatrick17k / DermNet NZ seborrheic dermatitis subset (not Seborrheic Keratoses).",
    "D20_Rosacea": "Strictly separated from Acne via filename/curated folder filter.",
    "D23_Jerawat_Acne": "Strictly separated from Rosacea via filename/curated folder filter.",
    "D22_Skabies": "Filtered to exclude Lyme/tick/insect bite noise.",
    "D26_Herpes_Zoster": "Filtered to exclude HPV/STD noise.",
}

VALID_EXTS = {".jpg", ".jpeg", ".png", ".webp"}


def download_from_kaggle():
    RAW_DIR.mkdir(parents=True, exist_ok=True)
    cmd = [
        "kaggle", "datasets", "download",
        "-d", "shubhamgoel27/dermnet",
        "-p", str(RAW_DIR), "--unzip",
    ]
    print("Running:", " ".join(cmd))
    subprocess.run(cmd, check=True)


def load_fitzpatrick_map(csv_path: Optional[Path]) -> Dict[str, int]:
    """Load optional Fitzpatrick17k CSV mapping md5/filename -> Fitzpatrick scale (1..6)."""
    if not csv_path or not csv_path.exists():
        return {}
    mapping: Dict[str, int] = {}
    with open(csv_path, "r", encoding="utf-8", errors="ignore") as f:
        reader = csv.DictReader(f)
        for row in reader:
            scale_raw = row.get("fitzpatrick_scale") or row.get("fitzpatrick") or ""
            try:
                scale = int(float(scale_raw))
            except ValueError:
                continue
            key = (row.get("md5hash") or row.get("filename") or "").strip().lower()
            if key:
                mapping[key] = scale
    return mapping


def _passes_filter(class_name: str, img_path: Path, folder_name: str) -> bool:
    # Curated exact class folders bypass mixed-folder filename filtering
    if folder_name == class_name or folder_name in {"Rosacea", "Acne", "Scabies", "Herpes Zoster", "Seborrheic Dermatitis"}:
        return True
    flt = CLASS_FILTERS.get(class_name)
    if not flt:
        return True
    inc, exc = flt
    name = img_path.stem.lower()
    if any(bad in name for bad in exc):
        return False
    if inc and not any(good in name for good in inc):
        return False
    return True


def organize_and_split(
    max_per_class: int = 800,
    seed: int = 42,
    fitzpatrick_csv: Optional[Path] = None,
):
    rng = random.Random(seed)
    fitz_map = load_fitzpatrick_map(fitzpatrick_csv)

    if OUT_DIR.exists():
        shutil.rmtree(OUT_DIR)

    search_roots = [d for d in (RAW_DIR, CURATED_DIR) if d.exists()]
    if not search_roots:
        print(f"No raw dataset found in {RAW_DIR} or {CURATED_DIR}. Run --download or add curated folders.")
        sys.exit(1)

    summary_rows = []
    for class_name, src_folders in CLASS_MAP.items():
        files: List[Tuple[Path, int]] = []
        seen_hashes = set()
        for root in search_roots:
            for folder in src_folders:
                for candidate in root.rglob(folder):
                    if not candidate.is_dir():
                        continue
                    for img in candidate.rglob("*"):
                        if img.suffix.lower() not in VALID_EXTS:
                            continue
                        if not _passes_filter(class_name, img, candidate.name):
                            continue
                        h = hashlib.md5(img.read_bytes()).hexdigest()
                        if h in seen_hashes:
                            continue
                        seen_hashes.add(h)
                        fp_scale = fitz_map.get(h) or fitz_map.get(img.name.lower()) or 0
                        files.append((img, fp_scale))

        # Prioritize Fitzpatrick III-V (Indonesian skin tone range) when downsampling
        fp_target = [x for x in files if x[1] in (3, 4, 5)]
        fp_other = [x for x in files if x[1] not in (3, 4, 5)]
        rng.shuffle(fp_target)
        rng.shuffle(fp_other)
        selected = (fp_target + fp_other)[:max_per_class]
        rng.shuffle(selected)

        n = len(selected)
        n_fp35 = sum(1 for _, s in selected if s in (3, 4, 5))
        n_train = int(n * 0.8)
        n_val = int(n * 0.1)

        splits = {
            "train": selected[:n_train],
            "val": selected[n_train : n_train + n_val],
            "test": selected[n_train + n_val :],
        }
        for split_name, split_files in splits.items():
            dest = OUT_DIR / split_name / class_name
            dest.mkdir(parents=True, exist_ok=True)
            for idx, (src, _) in enumerate(split_files):
                shutil.copy2(src, dest / f"{class_name}_{idx:04d}{src.suffix.lower()}")

        note = CLASS_NOTES.get(class_name, "")
        if n == 0:
            note = f"[EMPTY - needs curated source] {note}".strip()

        summary_rows.append([
            class_name, n, len(splits["train"]), len(splits["val"]), len(splits["test"]), n_fp35, note
        ])
        print(
            f"  {class_name}: total={n} "
            f"(train={len(splits['train'])}, val={len(splits['val'])}, test={len(splits['test'])}, "
            f"fitzpatrick_III_V={n_fp35})"
        )

    with open(SUMMARY_CSV, "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["class_id", "total", "train", "val", "test", "fitzpatrick_iii_v_count", "notes"])
        w.writerows(summary_rows)
    print(f"Summary written to {SUMMARY_CSV}")


def check_dataset():
    if not OUT_DIR.exists():
        print(f"Dataset split not found at {OUT_DIR}. Run with --download first.")
        sys.exit(1)
    for split in ["train", "val", "test"]:
        total = sum(1 for p in (OUT_DIR / split).rglob("*") if p.suffix.lower() in VALID_EXTS)
        print(f"{split}: {total} images")


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--download", action="store_true", help="Download DermNet via Kaggle CLI")
    p.add_argument("--max-per-class", type=int, default=800)
    p.add_argument("--fitzpatrick-csv", type=Path, default=None, help="Optional Fitzpatrick17k metadata CSV for skin-tone balancing")
    p.add_argument("--check", action="store_true", help="Check existing split counts")
    args = p.parse_args()

    if args.check:
        check_dataset()
        return
    if args.download:
        download_from_kaggle()
    organize_and_split(
        max_per_class=args.max_per_class,
        fitzpatrick_csv=args.fitzpatrick_csv,
    )


if __name__ == "__main__":
    main()
