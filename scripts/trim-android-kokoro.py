#!/usr/bin/env python3
"""
Trim `kokoro-int8-multi-lang-v1_1` (`voices.bin` + `model.int8.onnx` metadata)
from 103 speakers (~53.8 MB) down to 10 curated Chinese + English voices (~5.2 MB),
updating ONNX ModelProto `metadata_props` (`n_speakers` and `speaker_names`) cleanly
using pure-Python protobuf wire-format parsing (zero external Python dependencies).
"""
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RAW_DIR = ROOT / "models" / "kokoro-android-raw"
OUT_DIR = ROOT / "android" / "app" / "src" / "main" / "assets" / "models" / "kokoro"

# 10 curated voices (5 Chinese female, 3 Chinese male, 2 English female)
# matching the exact voice IDs bundled on iOS Kokoro CoreML!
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


def read_varint(buf: bytes, pos: int):
    val = 0
    shift = 0
    while True:
        b = buf[pos]
        pos += 1
        val |= (b & 0x7F) << shift
        if not (b & 0x80):
            return val, pos
        shift += 7


def encode_varint(val: int) -> bytes:
    out = bytearray()
    while True:
        b = val & 0x7F
        val >>= 7
        if val:
            out.append(b | 0x80)
        else:
            out.append(b)
            return bytes(out)


def encode_string_string_entry(key: str, value: str) -> bytes:
    kb = key.encode("utf-8")
    vb = value.encode("utf-8")
    return b"\x0a" + encode_varint(len(kb)) + kb + b"\x12" + encode_varint(len(vb)) + vb


def parse_string_string_entry(payload: bytes):
    pos = 0
    key = ""
    value = ""
    while pos < len(payload):
        tag, pos = read_varint(payload, pos)
        field = tag >> 3
        wire = tag & 7
        if wire == 2:
            length, pos = read_varint(payload, pos)
            data = payload[pos : pos + length]
            pos += length
            if field == 1:
                key = data.decode("utf-8", errors="replace")
            elif field == 2:
                value = data.decode("utf-8", errors="replace")
        else:
            raise ValueError(f"Unexpected wire type {wire} in StringStringEntryProto")
    return key, value


def skip_field(buf: bytes, pos: int, wire: int) -> int:
    if wire == 0:
        _, pos = read_varint(buf, pos)
        return pos
    if wire == 1:
        return pos + 8
    if wire == 2:
        length, pos = read_varint(buf, pos)
        return pos + length
    if wire == 5:
        return pos + 4
    raise ValueError(f"Unsupported protobuf wire type {wire}")


def patch_onnx_metadata(onnx_bytes: bytes, new_voices: list[str]):
    """
    ONNX ModelProto field 14 (wire type 2) is `repeated StringStringEntryProto metadata_props`.
    Returns (patched_bytes, original_speaker_names, style_dim_floats).
    """
    pos = 0
    out = bytearray()
    orig_speakers = []
    style_dim = [510, 1, 256]

    while pos < len(onnx_bytes):
        field_start = pos
        tag, pos = read_varint(onnx_bytes, pos)
        field_num = tag >> 3
        wire = tag & 7
        if field_num == 14 and wire == 2:
            length, pos = read_varint(onnx_bytes, pos)
            entry_bytes = onnx_bytes[pos : pos + length]
            pos += length
            k, v = parse_string_string_entry(entry_bytes)
            if k == "speaker_names":
                orig_speakers = [s.strip() for s in v.split(",") if s.strip()]
                new_entry = encode_string_string_entry(k, ",".join(new_voices))
                out.extend(encode_varint((14 << 3) | 2))
                out.extend(encode_varint(len(new_entry)))
                out.extend(new_entry)
            elif k == "n_speakers":
                new_entry = encode_string_string_entry(k, str(len(new_voices)))
                out.extend(encode_varint((14 << 3) | 2))
                out.extend(encode_varint(len(new_entry)))
                out.extend(new_entry)
            else:
                if k == "style_dim":
                    style_dim = [int(x.strip()) for x in v.split(",") if x.strip()]
                out.extend(onnx_bytes[field_start:pos])
        else:
            pos = skip_field(onnx_bytes, pos, wire)
            out.extend(onnx_bytes[field_start:pos])

    return bytes(out), orig_speakers, style_dim


def main():
    model_src = RAW_DIR / "model.int8.onnx"
    voices_src = RAW_DIR / "voices.bin"
    if not model_src.exists() or not voices_src.exists():
        print("Error: raw kokoro model files not found in", RAW_DIR, file=sys.stderr)
        sys.exit(1)

    OUT_DIR.mkdir(parents=True, exist_ok=True)

    print("Parsing & patching model.int8.onnx metadata...")
    onnx_raw = model_src.read_bytes()
    patched_onnx, orig_speakers, style_dim = patch_onnx_metadata(onnx_raw, CURATED_VOICES)
    if not orig_speakers:
        raise RuntimeError("Could not find speaker_names metadata in model.int8.onnx")

    print(f"Original speakers: {len(orig_speakers)}, style_dim: {style_dim}")
    floats_per_speaker = 1
    for d in style_dim:
        floats_per_speaker *= d
    bytes_per_speaker = floats_per_speaker * 4

    voices_raw = voices_src.read_bytes()
    expected_bytes = len(orig_speakers) * bytes_per_speaker
    assert len(voices_raw) == expected_bytes, (
        f"voices.bin size mismatch: got {len(voices_raw)}, expected {expected_bytes}"
    )

    trimmed_voices = bytearray()
    for name in CURATED_VOICES:
        idx = orig_speakers.index(name)
        start = idx * bytes_per_speaker
        trimmed_voices.extend(voices_raw[start : start + bytes_per_speaker])

    (OUT_DIR / "model.int8.onnx").write_bytes(patched_onnx)
    (OUT_DIR / "voices.bin").write_bytes(bytes(trimmed_voices))

    for fname in [
        "tokens.txt",
        "lexicon-zh.txt",
        "lexicon-us-en.txt",
        "lexicon-gb-en.txt",
        "date-zh.fst",
        "number-zh.fst",
        "phone-zh.fst",
    ]:
        src = RAW_DIR / fname
        if src.exists():
            shutil.copy2(src, OUT_DIR / fname)

    # Reuse espeak-ng-data from local epub_listener_v63 if present, else RAW_DIR
    espeak_dest = OUT_DIR / "espeak-ng-data"
    if not espeak_dest.exists():
        local_espeak = Path("/Volumes/external/workplace/epub_listener_v63/assets/models/matcha/espeak-ng-data")
        if local_espeak.exists():
            shutil.copytree(local_espeak, espeak_dest)

    # Verify patched ONNX metadata roundtrip
    _, check_speakers, _ = patch_onnx_metadata((OUT_DIR / "model.int8.onnx").read_bytes(), CURATED_VOICES)
    assert check_speakers == CURATED_VOICES

    total_mb = sum(p.stat().st_size for p in OUT_DIR.rglob("*") if p.is_file()) / (1024 * 1024)
    print(f"Trimmed voices.bin: {len(voices_raw)/1e6:.1f} MB -> {len(trimmed_voices)/1e6:.2f} MB ({len(CURATED_VOICES)} voices)")
    print(f"Android bundled Kokoro asset dir ready: {OUT_DIR} ({total_mb:.1f} MB total)")


if __name__ == "__main__":
    main()
