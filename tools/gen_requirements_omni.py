#!/usr/bin/env python3
"""Generate requirements-omni.txt: omni035-venv packages minus vllm-mars image
packages, with exact verified versions. Run on the real machine."""
import re

REQ = "/home/test/vllm-mars-image-build/context/requirements-image.txt"
FREEZE = "/tmp/freeze.txt"
OUT = "/home/test/mars-hpcc-docker-materials/requirements-omni.txt"


def norm(n):
    return n.lower().replace("_", "-")


base = {}  # norm-name -> version pinned in the vllm-mars image
for line in open(REQ):
    line = line.strip()
    if "==" in line:
        n, v = line.split("==", 1)
        base[norm(n)] = v

out = []
missing = set()
for line in open(FREEZE):
    line = line.strip()
    if "==" not in line:
        continue
    n, v = line.split("==", 1)
    nn = norm(n)
    if nn in ("pip", "setuptools", "wheel"):
        continue
    # omni core wheels pinned explicitly by the Dockerfile
    if nn in ("vllm-omni", "vllm-omni-mars"):
        continue
    # additions (not in image) OR version changes vs the image
    if nn not in base or base[nn] != v:
        out.append(f"{n}=={v}")

out.sort(key=str.lower)
with open(OUT, "w") as f:
    f.write("\n".join(out) + "\n")

# report which base-complement names we could not pin (sanity)
want = set()
for line in open("/tmp/nB.txt"):
    want.add(line.strip())
for name in sorted(want - set(base) - {"pip", "setuptools", "wheel", "vllm-omni", "vllm-omni-mars"}):
    if not any(norm(l.split("==", 1)[0]) == name for l in out):
        missing.add(name)
print(f"wrote {len(out)} pins to {OUT}")
print(f"unpinned names: {sorted(missing) if missing else 'none'}")