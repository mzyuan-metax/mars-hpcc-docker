#!/usr/bin/env python3
"""Collect omni image wheels on the build machine.

For every pin in requirements-omni.txt (plus the two omni core wheels), find
a matching .whl in the known wheel source dirs and copy it into the output
dir. Reports anything missing. Run on the real (build) machine:

    python3 resolve_omni_wheels.py \
        --req ~/mars-hpcc-docker/vllm-omni-mars/requirements-omni.txt \
        --out ~/mars-hpcc-docker-materials/omni-wheels

Wheel filename matching is normalization-tolerant (dashes/underscores/case)
and exact on the version component.
"""
import argparse
import os
import re
import shutil
import sys

DEFAULT_SOURCES = [
    os.path.expanduser("~/omni035-wheelhouse/closure"),
    os.path.expanduser("~/omni035-wheelhouse"),
    os.path.expanduser("~/fa-offline"),
    os.path.expanduser("~/fa-offline/wheels"),
    os.path.expanduser("~/vllm-build/dist"),
    os.path.expanduser("~/vllm-build/eco-wheels"),
    os.path.expanduser("~/hcoplib-src/dist"),
    os.path.expanduser("~/mars-hpcc-docker-materials/omni-extra"),
]

OMNI_CORE = [
    # (dist, version) — final omni plugin carries the KV-cache patch
    ("vllm_omni", "0.35.0rc1+hpcc3.10.2.6.torch2.13.0"),
    ("vllm_omni_mars", "0.35.0+g1b0ec5b.hpcc3.10.2.6.torch2.13.0"),
]


def norm_dist(s: str) -> str:
    return re.sub(r"[-_.]+", "-", s).lower()


def wheel_dist_ver(fname: str):
    """Return (dist, ver) from a wheel filename, or None."""
    if not fname.endswith(".whl"):
        return None
    parts = fname[:-4].split("-")
    if len(parts) < 2:
        return None
    return parts[0], parts[1]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--req", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--sources", nargs="*", default=DEFAULT_SOURCES)
    args = ap.parse_args()

    pins = []
    for line in open(args.req):
        line = line.strip()
        if line and "==" in line:
            n, v = line.split("==", 1)
            pins.append((n, v))
    wanted = list(pins) + OMNI_CORE

    os.makedirs(args.out, exist_ok=True)
    # index all wheels in source dirs
    index = {}  # (norm_dist, ver) -> path
    for d in args.sources:
        if not os.path.isdir(d):
            continue
        for f in os.listdir(d):
            dv = wheel_dist_ver(f)
            if dv:
                index.setdefault((norm_dist(dv[0]), dv[1]), os.path.join(d, f))

    found, missing = [], []
    for name, ver in wanted:
        key = (norm_dist(name), ver)
        if key in index:
            src = index[key]
            dst = os.path.join(args.out, os.path.basename(src))
            if not os.path.exists(dst) or os.path.getsize(dst) != os.path.getsize(src):
                shutil.copy2(src, dst)
            found.append((name, ver, src))
        else:
            missing.append((name, ver))

    print(f"found {len(found)}/{len(wanted)} -> {args.out}")
    if missing:
        print("MISSING:")
        for n, v in missing:
            print(f"  {n}=={v}")
        sys.exit(1)


if __name__ == "__main__":
    main()