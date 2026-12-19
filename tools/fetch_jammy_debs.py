#!/usr/bin/env python3
"""Fetch Ubuntu 22.04 (jammy) .deb packages + transitive Depends closure from
the Aliyun mirror, for OFFLINE install inside docker builds.

Usage:
    python3 fetch_jammy_debs.py <outdir> <pkg1> <pkg2> ...

Resolves Depends/Pre-Depends against jammy / jammy-updates / jammy-security
(main + universe, amd64) and downloads every needed .deb into <outdir>.
Already-downloaded files are skipped (idempotent).
"""
import gzip
import os
import subprocess
import sys

MIRROR = "https://mirrors.aliyun.com/ubuntu"
SUITES = {
    "jammy": ["main", "universe"],
    "jammy-updates": ["main", "universe"],
    "jammy-security": ["main", "universe"],
}
ARCH = "amd64"


def fetch(url: str) -> bytes:
    """Fetch via curl (hard timeouts + retries); urllib proved unreliable here."""
    r = subprocess.run(
        ["curl", "-fsSL", "--max-time", "90", "--retry", "3", "--retry-delay", "2", url],
        capture_output=True, timeout=300,
    )
    if r.returncode != 0:
        raise RuntimeError(f"curl rc={r.returncode}: {r.stderr.decode()[:200]}")
    return r.stdout


def parse_packages(blob: bytes):
    """Yield dicts for each stanza of a Debian Packages file."""
    text = gzip.decompress(blob).decode("utf-8", "replace")
    for stanza in text.split("\n\n"):
        if not stanza.strip():
            continue
        entry = {}
        for line in stanza.split("\n"):
            if line.startswith((" ", "\t")):  # continuation
                continue
            if ":" in line:
                k, v = line.split(":", 1)
                entry[k.strip()] = v.strip()
        if "Package" in entry:
            yield entry


def dep_groups(field: str):
    """Split a Depends/Pre-Depends field into conjunction groups separated by
    ','; each group is a list of '|' alternatives (any one satisfies it)."""
    if not field:
        return []
    groups = []
    for conj in field.split(","):
        alts = []
        for alt in conj.split("|"):
            name = alt.split()[0].split("(")[0].strip().split(":")[0]
            if name:
                alts.append(name)
        if alts:
            groups.append(alts)
    return groups


def main():
    if len(sys.argv) < 3:
        print(__doc__)
        sys.exit(2)
    outdir = sys.argv[1]
    args = sys.argv[2:]
    base_file = None
    if args and args[0] == "--base":
        base_file = args[1]
        args = args[2:]
    seeds = args
    os.makedirs(outdir, exist_ok=True)

    # packages already present in the base image -> never download
    presatisfied = set()
    if base_file:
        presatisfied = {l.strip() for l in open(base_file) if l.strip()}
        print(f"[base] {len(presatisfied)} packages pre-satisfied from {base_file}", flush=True)

    # 1. build package index
    index = {}  # name -> entry (latest suite wins; updates/security override base)
    for suite in ("jammy", "jammy-updates", "jammy-security"):
        for comp in SUITES[suite]:
            url = f"{MIRROR}/dists/{suite}/{comp}/binary-{ARCH}/Packages.gz"
            print(f"[index] {url}", flush=True)
            try:
                blob = fetch(url)
            except Exception as e:
                print(f"[index] FAILED: {e}", flush=True)
                continue
            for entry in parse_packages(blob):
                if entry.get("Architecture", ARCH) not in (ARCH, "all"):
                    continue
                index[entry["Package"]] = entry
    print(f"[index] {len(index)} packages indexed", flush=True)

    # 2. BFS closure over Depends + Pre-Depends
    needed = {}  # name -> entry
    queue = list(seeds)
    missing_seeds = [s for s in seeds if s not in index]
    if missing_seeds:
        print(f"[resolve] seed packages NOT in index: {missing_seeds}", flush=True)
    while queue:
        name = queue.pop(0)
        if name in needed or name in presatisfied or name not in index:
            continue
        entry = index[name]
        needed[name] = entry
        for field in ("Pre-Depends", "Depends"):
            for alts in dep_groups(entry.get(field, "")):
                # group satisfied if any alternative is already handled
                if any(a in needed or a in presatisfied for a in alts):
                    continue
                # queue the first alternative that exists in the index
                for a in alts:
                    if a in index:
                        queue.append(a)
                        break
    print(f"[resolve] closure size: {len(needed)} packages", flush=True)

    # 3. download
    ok, skip, fail = 0, 0, []
    for name, entry in sorted(needed.items()):
        fname = entry.get("Filename")  # e.g. pool/main/c/curl/curl_8.0-1ubuntu1.19_amd64.deb
        if not fname:
            continue
        dest = os.path.join(outdir, os.path.basename(fname))
        if os.path.exists(dest) and os.path.getsize(dest) > 0:
            skip += 1
            continue
        url = f"{MIRROR}/{fname}"
        print(f"[download] {name}: {url}", flush=True)
        try:
            subprocess.run(
                ["curl", "-fsSL", "--max-time", "120", "--retry", "3", "--retry-delay", "2",
                 "-o", dest + ".part", url],
                check=True, capture_output=True, timeout=400,
            )
            os.rename(dest + ".part", dest)
            ok += 1
        except Exception as e:
            print(f"[download] FAILED {name}: {e}", flush=True)
            fail.append(name)
    print(f"[done] downloaded={ok} skipped={skip} failed={fail}", flush=True)
    sys.exit(1 if fail else 0)


if __name__ == "__main__":
    main()
