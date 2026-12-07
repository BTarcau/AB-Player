# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "huggingface_hub"]
# ///
"""Gets Phonon voice files ready for the app (run by setup-phonon.sh).

Gradium Studio's "Download for Phonon" gives a `speaker_wavs` file: raw speaker
latents, which the desktop and Python Phonon put through the model's speaker
projection when they load them. The iPhone's Core ML Phonon only reads `emb`
files, the projection already applied. This:
  - writes the projection (bf16 in the checkpoint) to RUNTIME/speaker-proj.f32,
    so the app can convert files added from the Files app itself;
  - converts every voice file in RUNTIME/voices/ that still holds `speaker_wavs`.

Usage: uv run Scripts/phonon-voices.py RUNTIME
"""
import json
import struct
import sys
from pathlib import Path

import numpy as np
from huggingface_hub import hf_hub_download

REPO, REVISION = "gradium/phonon-31m-en", "92741c5b07d085ff840e26fea8ce43110b87852f"
KEY = "flow_lm.condition_provider.conditioners.speaker_wavs.output_proj.weight"


def read(path):
    with open(path, "rb") as f:
        n = struct.unpack("<Q", f.read(8))[0]
        header = json.loads(f.read(n))
        data = f.read()
    return header, data


def tensor(header, data, key):
    e = header[key]
    a, b = e["data_offsets"]
    raw = data[a:b]
    if e["dtype"] == "BF16":
        x = (np.frombuffer(raw, np.uint16).astype(np.uint32) << 16).view(np.float32)
    elif e["dtype"] == "F32":
        x = np.frombuffer(raw, np.float32)
    else:
        sys.exit(f"{key}: unexpected dtype {e['dtype']}")
    return x.reshape(e["shape"])


def write_emb(path, emb):
    emb = np.ascontiguousarray(emb, np.float32)
    header = json.dumps({"emb": {"dtype": "F32", "shape": list(emb.shape), "data_offsets": [0, emb.nbytes]}}).encode()
    header += b" " * (-len(header) % 8)
    with open(path, "wb") as f:
        f.write(struct.pack("<Q", len(header)) + header + emb.tobytes())


runtime = Path(sys.argv[1])
model = hf_hub_download(REPO, "model.safetensors", revision=REVISION)
w = tensor(*read(model), KEY)  # [d_model, latent]
w.astype("<f4").tofile(runtime / "speaker-proj.f32")
for v in sorted((runtime / "voices").glob("*.safetensors")):
    h, d = read(v)
    if "speaker_wavs" in h:
        lat = tensor(h, d, "speaker_wavs")  # [1, C, T]
        write_emb(v, (lat[0].T @ w.T)[None])
        print(f"converted {v.stem}")
