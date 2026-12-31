#!/usr/bin/env python3
"""
Download the exact compiled CoreML (`ANE-zh`) files required by FluidAudio's
`KokoroAneManager(variant: .mandarin, version: .legacy)` so the iOS app runs
100% offline with zero network downloads at runtime.
"""
import concurrent.futures
import json
import os
import sys
import urllib.request
from pathlib import Path

REPO = "FluidInference/kokoro-82m-coreml"
API_BASE = f"https://huggingface.co/api/models/{REPO}/tree/main"
DL_BASE = f"https://huggingface.co/{REPO}/resolve/main"

ROOT = Path(__file__).resolve().parent.parent
OUT_REPO_DIR = ROOT / "models" / "kokoro-ios-coreml" / "kokoro-82m-coreml" / "ANE-zh"

# Exact .mlmodelc bundles required by FluidAudio ModelNames.KokoroAne.requiredModelsZh
# plus KokoroVocoder_v2.mlmodelc (fp32 vocoder for long utterances on SME chips).
MLMODELC_BUNDLES = [
    "ANE-zh/KokoroAlbert.mlmodelc",
    "ANE-zh/KokoroPostAlbert.mlmodelc",
    "ANE-zh/KokoroAlignment.mlmodelc",
    "ANE-zh/KokoroProsody_v2.mlmodelc",
    "ANE-zh/KokoroNoise_v2.mlmodelc",
    "ANE-zh/KokoroVocoder.mlmodelc",
    "ANE-zh/KokoroVocoder_v2.mlmodelc",
    "ANE-zh/KokoroTail_v2.mlmodelc",
    "ANE-zh/g2pw/g2pw.mlmodelc",
]

CURATED_VOICES = [
    "zf_001",
    "zf_002",
    "zf_003",
    "zf_004",
    "zf_005",
    "zm_009",
    "zm_010",
    "zm_011",
    "af_maple",
    "af_sol",
]

DIRECT_FILES = [
    ("ANE-zh/vocab.json", "vocab.json"),
    ("ANE-zh/assets/pinyin_phrases.bin", "g2p/pinyin_phrases.bin"),
    ("ANE-zh/assets/pinyin_single.bin", "g2p/pinyin_single.bin"),
    ("ANE-zh/assets/jieba_hmm_start.bin", "g2p/jieba_hmm_start.bin"),
    ("ANE-zh/assets/jieba_hmm_trans.bin", "g2p/jieba_hmm_trans.bin"),
    ("ANE-zh/assets/jieba_hmm_emit.bin", "g2p/jieba_hmm_emit.bin"),
    ("ANE-zh/g2pw/vocab.txt", "g2pw/vocab.txt"),
    ("ANE-zh/g2pw/POLYPHONIC_CHARS.txt", "g2pw/POLYPHONIC_CHARS.txt"),
] + [(f"ANE-zh/voices/{v}.bin", f"voices/{v}.bin") for v in CURATED_VOICES]


def list_hf_files_recursive(subpath: str):
    url = f"{API_BASE}/{subpath}?recursive=true"
    req = urllib.request.Request(url, headers={"User-Agent": "epub-listener-fetch/1.0"})
    with urllib.request.urlopen(req, timeout=30) as resp:
        items = json.loads(resp.read().decode("utf-8"))
    return [item["path"] for item in items if item.get("type") == "file"]


def download_file(remote_path: str, local_rel: str):
    dest = OUT_REPO_DIR / local_rel
    if dest.exists() and dest.stat().st_size > 0:
        return f"skip {local_rel}"
    dest.parent.mkdir(parents=True, exist_ok=True)
    tmp = dest.with_suffix(dest.suffix + ".part")
    url = f"{DL_BASE}/{remote_path}"
    req = urllib.request.Request(url, headers={"User-Agent": "epub-listener-fetch/1.0"})
    with urllib.request.urlopen(req, timeout=120) as resp, open(tmp, "wb") as out:
        while True:
            chunk = resp.read(256 * 1024)
            if not chunk:
                break
            out.write(chunk)
    tmp.replace(dest)
    size_kb = dest.stat().st_size / 1024.0
    return f"ok   {local_rel} ({size_kb:.1f} KB)"


def main():
    tasks = list(DIRECT_FILES)
    for bundle in MLMODELC_BUNDLES:
        files = list_hf_files_recursive(bundle)
        for remote in files:
            assert remote.startswith("ANE-zh/")
            local_rel = remote[len("ANE-zh/"):]
            tasks.append((remote, local_rel))

    print(f"Downloading {len(tasks)} CoreML ANE-zh files into {OUT_REPO_DIR}...")
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        futures = [pool.submit(download_file, r, l) for r, l in tasks]
        for f in concurrent.futures.as_completed(futures):
            print(" ", f.result(), flush=True)

    total = sum(p.stat().st_size for p in OUT_REPO_DIR.rglob("*") if p.is_file())
    print(f"Done! Total bundled Kokoro CoreML ANE-zh size: {total / (1024 * 1024):.1f} MB")


if __name__ == "__main__":
    main()
