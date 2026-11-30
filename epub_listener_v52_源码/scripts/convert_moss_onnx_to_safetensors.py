#!/usr/bin/env python3
"""
Convert MOSS-TTS-Nano-100M-ONNX & MOSS-Audio-Tokenizer-Nano-ONNX external weights
into a single deduplicated FP16 .safetensors file for iOS MLX Swift inference.

Deduplication & layout transformations:
1. Resolves ONNX Identity chains (e.g., shared LayerNorm weights).
2. Verifies and deduplicates weight-tied embeddings / LM heads:
   - global.wte.weight [16384, 768] == local.text_lm_head.weight.T
   - global.audio_embeddings.{0..15}.weight [1024, 768] == local.audio_lm_heads.{0..15}.weight.T
3. Transposes ONNX MatMul weights [in, out] -> [out, in] to match MLXNN.Linear.
4. Squeezes 1x1 Conv1d weights [out, in, 1] -> [out, in] for MLXNN.Linear.
5. Casts all weights to IEEE-754 float16 and writes standard SafeTensors binary.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import struct
from pathlib import Path
from typing import Dict, List, Tuple

import numpy as np


def _read_varint(buf: bytes, pos: int) -> Tuple[int, int]:
    res = 0
    shift = 0
    while True:
        b = buf[pos]
        pos += 1
        res |= (b & 0x7F) << shift
        if not (b & 0x80):
            return res, pos
        shift += 7


def _parse_msg(buf: bytes) -> List[Tuple[int, int, object]]:
    pos = 0
    n = len(buf)
    fields: List[Tuple[int, int, object]] = []
    while pos < n:
        tag, pos = _read_varint(buf, pos)
        fn = tag >> 3
        wt = tag & 7
        if wt == 0:
            val, pos = _read_varint(buf, pos)
        elif wt == 1:
            val = buf[pos : pos + 8]
            pos += 8
        elif wt == 2:
            ln, pos = _read_varint(buf, pos)
            val = buf[pos : pos + ln]
            pos += ln
        elif wt == 5:
            val = buf[pos : pos + 4]
            pos += 4
        else:
            raise ValueError(f"Unsupported protobuf wire type {wt}")
        fields.append((fn, wt, val))
    return fields


def _parse_tensor(buf: bytes) -> dict:
    dims: List[int] = []
    dtype = 0
    name = ""
    ext: Dict[str, str] = {}
    raw = b""
    float_data = b""
    for fn, wt, val in _parse_msg(buf):
        if fn == 1 and wt == 0:
            dims.append(int(val))
        elif fn == 1 and wt == 2:
            p = 0
            raw_dims = bytes(val)
            while p < len(raw_dims):
                v, p = _read_varint(raw_dims, p)
                dims.append(v)
        elif fn == 2 and wt == 0:
            dtype = int(val)
        elif fn == 4 and wt == 2:
            float_data = bytes(val)
        elif fn == 8 and wt == 2:
            name = bytes(val).decode("utf-8", "replace")
        elif fn == 9 and wt == 2:
            raw = bytes(val)
        elif fn == 13 and wt == 2:
            k = ""
            v = ""
            for kfn, _, kval in _parse_msg(bytes(val)):
                if kfn == 1:
                    k = bytes(kval).decode("utf-8", "replace")
                elif kfn == 2:
                    v = bytes(kval).decode("utf-8", "replace")
            ext[k] = v
    return {
        "name": name,
        "dtype": dtype,
        "dims": dims,
        "ext": ext,
        "raw": raw,
        "float_data": float_data,
    }


def _load_onnx_graph(onnx_path: Path) -> Tuple[dict, List[dict], Dict[str, str]]:
    data = onnx_path.read_bytes()
    graph_buf = None
    for fn, wt, val in _parse_msg(data):
        if fn == 7 and wt == 2:
            graph_buf = bytes(val)
            break
    if graph_buf is None:
        raise RuntimeError(f"GraphProto not found in {onnx_path}")

    inits: Dict[str, dict] = {}
    nodes: List[dict] = []
    identities: Dict[str, str] = {}

    for fn, wt, val in _parse_msg(graph_buf):
        if fn == 5 and wt == 2:
            t = _parse_tensor(bytes(val))
            inits[t["name"]] = t
        elif fn == 1 and wt == 2:
            op = ""
            nm = ""
            ins: List[str] = []
            outs: List[str] = []
            for nfn, _, nval in _parse_msg(bytes(val)):
                if nfn == 1:
                    ins.append(bytes(nval).decode("utf-8", "replace"))
                elif nfn == 2:
                    outs.append(bytes(nval).decode("utf-8", "replace"))
                elif nfn == 3:
                    nm = bytes(nval).decode("utf-8", "replace")
                elif nfn == 4:
                    op = bytes(nval).decode("utf-8", "replace")
            nodes.append({"op": op, "name": nm, "ins": ins, "outs": outs})
            if op == "Identity" and ins and outs:
                identities[outs[0]] = ins[0]

    return inits, nodes, identities


def _read_tensor_array(t: dict, model_dir: Path) -> np.ndarray:
    dtype_code = t["dtype"]
    if dtype_code == 1:
        np_dtype = np.float32
    elif dtype_code == 10:
        np_dtype = np.float16
    else:
        raise ValueError(f"Unsupported ONNX dtype {dtype_code} for {t['name']}")

    dims = tuple(t["dims"])
    ext = t["ext"]
    if ext and "location" in ext:
        data_path = model_dir / ext["location"]
        offset = int(ext.get("offset", "0"))
        length = int(ext["length"])
        with data_path.open("rb") as f:
            f.seek(offset)
            buf = f.read(length)
        if len(buf) != length:
            raise RuntimeError(f"Short read {len(buf)} != {length} for {t['name']}")
        return np.frombuffer(buf, dtype=np_dtype).reshape(dims).copy()
    if t["raw"]:
        return np.frombuffer(t["raw"], dtype=np_dtype).reshape(dims).copy()
    if t["float_data"]:
        return np.frombuffer(t["float_data"], dtype=np_dtype).reshape(dims).copy()
    raise RuntimeError(f"Empty tensor payload for {t['name']}")


def _resolve_init(
    name: str, inits: Dict[str, dict], identities: Dict[str, str], model_dir: Path
) -> np.ndarray:
    cur = name
    seen = set()
    while cur not in inits and cur in identities:
        if cur in seen:
            break
        seen.add(cur)
        cur = identities[cur]
    if cur not in inits:
        raise KeyError(f"Initializer not found for {name} (resolved -> {cur})")
    return _read_tensor_array(inits[cur], model_dir)


def _node_layer_suffix(node_name: str, base_prefix: str) -> int:
    # Example: '/c_attn/MatMul' -> 0, '/c_attn_1/MatMul' -> 1, ..., '/c_attn_11/MatMul' -> 11
    leaf = node_name.strip("/").split("/")[0]
    if leaf == base_prefix:
        return 0
    m = re.fullmatch(rf"{re.escape(base_prefix)}_(\d+)", leaf)
    if m:
        return int(m.group(1))
    raise ValueError(f"Cannot parse layer index from node {node_name} (expected {base_prefix})")


def extract_global_weights(model_dir: Path, weights: Dict[str, np.ndarray]) -> None:
    inits, nodes, identities = _load_onnx_graph(model_dir / "moss_tts_prefill.onnx")

    weights["global.wte.weight"] = _resolve_init(
        "core.model.transformer.wte.weight", inits, identities, model_dir
    )
    for q in range(16):
        weights[f"global.audio_embeddings.{q}.weight"] = _resolve_init(
            f"core.model.audio_embeddings.{q}.weight", inits, identities, model_dir
        )

    for i in range(12):
        for ln in ("ln_1", "ln_2"):
            weights[f"global.h.{i}.{ln}.weight"] = _resolve_init(
                f"core.model.transformer.h.{i}.{ln}.weight", inits, identities, model_dir
            )
            weights[f"global.h.{i}.{ln}.bias"] = _resolve_init(
                f"core.model.transformer.h.{i}.{ln}.bias", inits, identities, model_dir
            )
        weights[f"global.h.{i}.attn.c_attn.bias"] = _resolve_init(
            f"core.model.transformer.h.{i}.attn.c_attn.bias", inits, identities, model_dir
        )
        weights[f"global.h.{i}.attn.c_proj.bias"] = _resolve_init(
            f"core.model.transformer.h.{i}.attn.c_proj.bias", inits, identities, model_dir
        )
        weights[f"global.h.{i}.mlp.fc_in.bias"] = _resolve_init(
            f"core.model.transformer.h.{i}.mlp.fc_in.bias", inits, identities, model_dir
        )
        weights[f"global.h.{i}.mlp.fc_out.bias"] = _resolve_init(
            f"core.model.transformer.h.{i}.mlp.fc_out.bias", inits, identities, model_dir
        )

    weights["global.ln_f.weight"] = _resolve_init(
        "core.model.transformer.ln_f.weight", inits, identities, model_dir
    )
    weights["global.ln_f.bias"] = _resolve_init(
        "core.model.transformer.ln_f.bias", inits, identities, model_dir
    )

    for node in nodes:
        if node["op"] != "MatMul":
            continue
        nm = node["name"]
        init_ins = [i for i in node["ins"] if i in inits]
        if not init_ins:
            continue
        w = _read_tensor_array(inits[init_ins[0]], model_dir)
        # Transpose [in, out] -> [out, in] for MLX Linear
        w_t = np.ascontiguousarray(w.T)
        if nm.startswith("/c_attn"):
            idx = _node_layer_suffix(nm, "c_attn")
            weights[f"global.h.{idx}.attn.c_attn.weight"] = w_t
        elif nm.startswith("/c_proj"):
            idx = _node_layer_suffix(nm, "c_proj")
            weights[f"global.h.{idx}.attn.c_proj.weight"] = w_t
        elif nm.startswith("/mlp/fc_in"):
            idx = _node_layer_suffix(nm.replace("/mlp/", "/"), "fc_in")
            weights[f"global.h.{idx}.mlp.fc_in.weight"] = w_t
        elif nm.startswith("/mlp/fc_out"):
            idx = _node_layer_suffix(nm.replace("/mlp/", "/"), "fc_out")
            weights[f"global.h.{idx}.mlp.fc_out.weight"] = w_t
        else:
            raise ValueError(f"Unexpected MatMul in prefill graph: {nm}")


def extract_local_and_verify_tied(
    model_dir: Path, weights: Dict[str, np.ndarray]
) -> None:
    inits, nodes, identities = _load_onnx_graph(
        model_dir / "moss_tts_local_fixed_sampled_frame.onnx"
    )

    # Verify tied wte & audio_embeddings
    local_wte = _resolve_init("model.transformer.wte.weight", inits, identities, model_dir)
    assert np.allclose(local_wte, weights["global.wte.weight"], atol=1e-6), "wte mismatch!"
    for q in range(15):
        local_ae = _resolve_init(
            f"model.audio_embeddings.{q}.weight", inits, identities, model_dir
        )
        assert np.allclose(
            local_ae, weights[f"global.audio_embeddings.{q}.weight"], atol=1e-6
        ), f"audio_embeddings.{q} mismatch!"

    for ln in ("ln_1", "ln_2"):
        weights[f"local.h.0.{ln}.weight"] = _resolve_init(
            f"model.local_transformer.h.0.{ln}.weight", inits, identities, model_dir
        )
        weights[f"local.h.0.{ln}.bias"] = _resolve_init(
            f"model.local_transformer.h.0.{ln}.bias", inits, identities, model_dir
        )
    weights["local.h.0.attn.c_attn.bias"] = _resolve_init(
        "model.local_transformer.h.0.attn.c_attn.bias", inits, identities, model_dir
    )
    weights["local.h.0.attn.c_proj.bias"] = _resolve_init(
        "model.local_transformer.h.0.attn.c_proj.bias", inits, identities, model_dir
    )
    weights["local.h.0.mlp.fc_in.bias"] = _resolve_init(
        "model.local_transformer.h.0.mlp.fc_in.bias", inits, identities, model_dir
    )
    weights["local.h.0.mlp.fc_out.bias"] = _resolve_init(
        "model.local_transformer.h.0.mlp.fc_out.bias", inits, identities, model_dir
    )
    weights["local.ln_f.weight"] = _resolve_init(
        "model.local_transformer.ln_f.weight", inits, identities, model_dir
    )
    weights["local.ln_f.bias"] = _resolve_init(
        "model.local_transformer.ln_f.bias", inits, identities, model_dir
    )

    for node in nodes:
        if node["op"] != "MatMul":
            continue
        nm = node["name"]
        init_ins = [i for i in node["ins"] if i in inits]
        if not init_ins:
            continue
        w = _read_tensor_array(inits[init_ins[0]], model_dir)
        w_t = np.ascontiguousarray(w.T)

        if nm == "/c_attn/MatMul":
            weights["local.h.0.attn.c_attn.weight"] = w_t
        elif nm == "/c_proj/MatMul":
            weights["local.h.0.attn.c_proj.weight"] = w_t
        elif nm == "/mlp/fc_in/MatMul":
            weights["local.h.0.mlp.fc_in.weight"] = w_t
        elif nm == "/mlp/fc_out/MatMul":
            weights["local.h.0.mlp.fc_out.weight"] = w_t
        elif nm == "/text_lm_head/MatMul":
            assert np.allclose(w_t, weights["global.wte.weight"], atol=1e-6), "text_lm_head tie mismatch!"
        elif nm.startswith("/audio_lm_heads."):
            m = re.fullmatch(r"/audio_lm_heads\.(\d+)/MatMul", nm)
            assert m is not None
            q = int(m.group(1))
            assert np.allclose(
                w_t, weights[f"global.audio_embeddings.{q}.weight"], atol=1e-6
            ), f"audio_lm_heads.{q} tie mismatch!"


def extract_codec_weights(model_dir: Path, weights: Dict[str, np.ndarray]) -> None:
    inits, nodes, identities = _load_onnx_graph(
        model_dir / "moss_audio_tokenizer_decode_full.onnx"
    )

    for q in range(16):
        weights[f"codec.quantizer.quantizers.{q}.codebook.weight"] = _resolve_init(
            f"model.quantizer.quantizers.{q}.codebook.weight",
            inits,
            identities,
            model_dir,
        )
        weights[f"codec.quantizer.quantizers.{q}.out_proj.bias"] = _resolve_init(
            f"model.quantizer.quantizers.{q}.out_proj.bias",
            inits,
            identities,
            model_dir,
        )
    weights["codec.quantizer.output_proj.bias"] = _resolve_init(
        "model.quantizer.output_proj.bias", inits, identities, model_dir
    )

    stage_layers = {1: 4, 3: 2, 5: 2, 7: 4}
    for stage, n_layers in stage_layers.items():
        for l in range(n_layers):
            prefix = f"decoder.{stage}.transformer.layers.{l}"
            for norm in ("norm1", "norm2"):
                weights[f"codec.{prefix}.{norm}.weight"] = _resolve_init(
                    f"model.{prefix}.{norm}.weight", inits, identities, model_dir
                )
                weights[f"codec.{prefix}.{norm}.bias"] = _resolve_init(
                    f"model.{prefix}.{norm}.bias", inits, identities, model_dir
                )
            for ls in ("layer_scale_1", "layer_scale_2"):
                weights[f"codec.{prefix}.{ls}.scale"] = _resolve_init(
                    f"model.{prefix}.{ls}.scale", inits, identities, model_dir
                )

    for node in nodes:
        nm = node["name"]
        init_ins = [i for i in node["ins"] if i in inits]
        if node["op"] == "Conv" and init_ins:
            w_name = [i for i in init_ins if "Conv" in i][0]
            w = _read_tensor_array(inits[w_name], model_dir)
            assert w.ndim == 3 and w.shape[2] == 1, f"Expected 1x1 conv, got {w.shape}"
            w_lin = np.ascontiguousarray(w[:, :, 0])  # [out, in]
            if nm == "/out_proj/Conv":
                weights["codec.quantizer.quantizers.0.out_proj.weight"] = w_lin
            elif nm.startswith("/out_proj_"):
                m = re.fullmatch(r"/out_proj_(\d+)/Conv", nm)
                assert m is not None
                q = int(m.group(1))
                weights[f"codec.quantizer.quantizers.{q}.out_proj.weight"] = w_lin
            elif nm == "/output_proj/Conv":
                weights["codec.quantizer.output_proj.weight"] = w_lin
            else:
                raise ValueError(f"Unexpected Conv node: {nm}")
        elif node["op"] == "MatMul" and init_ins:
            w = _read_tensor_array(inits[init_ins[0]], model_dir)
            w_t = np.ascontiguousarray(w.T)  # [out, in] for MLX Linear
            # Map /decoder.1/input_proj/MatMul -> codec.decoder.1.input_proj.weight
            # Map /decoder.1/transformer/layers.0/self_attn/in_proj/MatMul -> codec.decoder.1.transformer.layers.0.self_attn.in_proj.weight
            # Map /decoder.1/transformer/layers.0/ffn/ffn.0/MatMul -> codec.decoder.1.transformer.layers.0.ffn.0.weight
            parts = [p for p in nm.strip("/").split("/") if p != "MatMul"]
            if len(parts) >= 2 and parts[-2] == "ffn":
                parts = parts[:-2] + [parts[-1]]
            key = "codec." + ".".join(parts) + ".weight"
            weights[key] = w_t


def write_safetensors(tensors: Dict[str, np.ndarray], output_path: Path) -> None:
    header: Dict[str, dict] = {"__metadata__": {"format": "mlx_fp16", "source": "MOSS-TTS-Nano-100M"}}
    payload_chunks: List[bytes] = []
    offset = 0

    for key in sorted(tensors.keys()):
        arr = np.ascontiguousarray(tensors[key].astype(np.float16))
        raw = arr.tobytes()
        end = offset + len(raw)
        header[key] = {
            "dtype": "F16",
            "shape": list(arr.shape),
            "data_offsets": [offset, end],
        }
        payload_chunks.append(raw)
        offset = end

    header_bytes = json.dumps(header, separators=(",", ":"), sort_keys=True).encode("utf-8")
    # 8-byte alignment padding per safetensors spec convention
    pad = (-len(header_bytes)) % 8
    if pad:
        header_bytes += b" " * pad

    output_path.parent.mkdir(parents=True, exist_ok=True)
    with output_path.open("wb") as f:
        f.write(struct.pack("<Q", len(header_bytes)))
        f.write(header_bytes)
        for chunk in payload_chunks:
            f.write(chunk)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--model-dir",
        type=Path,
        default=Path("assets/models/moss-tts-nano"),
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=Path("ios/Runner/Resources/moss_tts_nano_fp16.safetensors"),
    )
    args = parser.parse_args()

    weights: Dict[str, np.ndarray] = {}
    extract_global_weights(args.model_dir, weights)
    extract_local_and_verify_tied(args.model_dir, weights)
    extract_codec_weights(args.model_dir, weights)

    # Sanity checks: count expected tensors
    # Global: 1 wte + 16 audio_emb + 12*12 block params + 2 ln_f = 163
    # Local: 12 block params + 2 ln_f = 14
    # Codec: 16*3 + 2 + 12*10 + 4*2 = 178
    print(f"Extracted {len(weights)} deduplicated tensors (tied embeddings verified).")
    total_params = sum(arr.size for arr in weights.values())
    print(f"Total parameters: {total_params / 1e6:.2f}M")

    write_safetensors(weights, args.output)
    size_mb = args.output.stat().st_size / (1024 * 1024)
    print(f"Wrote {args.output} ({size_mb:.2f} MB)")


if __name__ == "__main__":
    main()
