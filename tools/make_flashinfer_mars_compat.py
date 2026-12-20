#!/usr/bin/env python3
"""mars flashinfer compatibility stub generator.

sglang 0.5.x (mars port) references flashinfer APIs newer than the mars
flashinfer 0.2.6 build provides (fused_moe.core, moe_ep, autotuner,
comm.mnnvl, cute_dsl.*, fp4_quantization, ...). Most references are
lazy/guarded, but a few are EAGER (server startup import chain) and crash
the server.

This generator walks the sglang package, collects every
`flashinfer.X[.Y...]` reference, determines which are unresolvable against
the installed flashinfer, and creates compatibility stubs:

  * missing top-level module  flashinfer.M       -> flashinfer/M.py stub
  * submodule of an existing .py module
    (flashinfer.M.S where M.py exists)           -> M.py converted to M/
    package (M/__init__.py = original contents
    + module __getattr__ fallback) + M/S.py stub
  * missing submodule inside an existing package -> P/S.py stub

Stubs define a module-level `__getattr__` returning a `_Stub`: calling it
raises NotImplementedError (unsupported on the mars stack — dormant), except
decorator usage (single callable arg / no args) which passes through.

Run inside the target environment. Idempotent.

Usage:
    python3 make_flashinfer_mars_compat.py [--site-packages DIR] [--dry-run]
"""
import argparse
import os
import re

_STUB_META = '''

class _StubMeta(type):
    """Metaclass making a stub symbol simultaneously:
    - subclassable   (class X(StubSym): ...)
    - callable       (StubSym(...) raises NotImplementedError — dormant feature)
    - decorator      (@StubSym / @StubSym(...) pass through)
    - attribute host (StubSym.ANY -> nested stub)
    """

    def __call__(cls, *args, **kwargs):
        if len(args) == 1 and callable(args[0]) and not kwargs:
            return args[0]
        if not args:
            return lambda f: f
        raise NotImplementedError(
            "flashinfer." + cls.__stub_dotted__
            + " is not available on the mars flashinfer stack"
        )

    def __getattr__(cls, name):
        if name.startswith("__"):
            raise AttributeError(name)
        return _make_stub(cls.__stub_dotted__ + "." + name)


_stub_cache = {}


def _make_stub(dotted):
    cls = _stub_cache.get(dotted)
    if cls is None:
        cls = _StubMeta("Stub[" + dotted + "]", (), {"__stub_dotted__": dotted})
        _stub_cache[dotted] = cls
    return cls


def __getattr__(name):
    if name.startswith("__"):
        raise AttributeError(name)
    return _make_stub("MODNAME." + name)
'''

_STUB_BODY = '''"""mars flashinfer compatibility stub (auto-generated).

Upstream sglang references a newer flashinfer API than the mars flashinfer
0.2.6 build provides. This stub keeps imports alive (including subclassing
and decorator usage); actual feature usage raises NotImplementedError
(the feature is unsupported on the mars stack).
"""
''' + _STUB_META

_HELPER_BODY = '''class _StubMeta(type):
    def __call__(cls, *args, **kwargs):
        if len(args) == 1 and callable(args[0]) and not kwargs:
            return args[0]
        if not args:
            return lambda f: f
        raise NotImplementedError(
            "flashinfer." + cls.__stub_dotted__
            + " is not available on the mars flashinfer stack"
        )

    def __getattr__(cls, name):
        if name.startswith("__"):
            raise AttributeError(name)
        return _make_stub(cls.__stub_dotted__ + "." + name)


_stub_cache = {}


def _make_stub(dotted):
    cls = _stub_cache.get(dotted)
    if cls is None:
        cls = _StubMeta("Stub[" + dotted + "]", (), {"__stub_dotted__": dotted})
        _stub_cache[dotted] = cls
    return cls


def get_stub(name):
    return _make_stub(name)
'''


def collect_refs(sglang_dir):
    pat = re.compile(r"^\s*(?:from|import)\s+(flashinfer(?:\.[A-Za-z0-9_]+)+)", re.M)
    refs = set()
    for root, dirs, files in os.walk(sglang_dir):
        dirs[:] = [d for d in dirs if d != "__pycache__"]
        for f in files:
            if not f.endswith(".py"):
                continue
            p = os.path.join(root, f)
            try:
                src = open(p, encoding="utf-8", errors="replace").read()
            except Exception:
                continue
            for m in pat.finditer(src):
                refs.add(m.group(1))
    return refs


def collect_toplevel_syms(sglang_dir):
    """Collect symbols imported directly from the flashinfer top level
    (`from flashinfer import A, B` / multi-line parenthesized form)."""
    pat1 = re.compile(r"^\s*from flashinfer import ([^\n(]+)$", re.M)
    pat2 = re.compile(r"^\s*from flashinfer import \(([^)]*)\)", re.M | re.S)
    syms = set()

    def _add(chunk):
        for item in chunk.split(","):
            item = item.strip()
            if not item or item.startswith("#"):
                continue
            name = item.split(" as ")[0].strip()
            if name and name.isidentifier():
                syms.add(name)

    for root, dirs, files in os.walk(sglang_dir):
        dirs[:] = [d for d in dirs if d != "__pycache__"]
        for f in files:
            if not f.endswith(".py"):
                continue
            p = os.path.join(root, f)
            try:
                src = open(p, encoding="utf-8", errors="replace").read()
            except Exception:
                continue
            for m in pat1.finditer(src):
                _add(m.group(1))
            for m in pat2.finditer(src):
                _add(m.group(1))
    return syms


_TOPLEVEL_BLOCK_TMPL = '''

# --- mars compat: top-level symbol stubs (auto-generated) ---
class _MarsCompatStubMeta(type):
    def __call__(cls, *args, **kwargs):
        if len(args) == 1 and callable(args[0]) and not kwargs:
            return args[0]
        if not args:
            return lambda f: f
        raise NotImplementedError(
            "flashinfer." + cls.__stub_dotted__
            + " is not available on the mars flashinfer stack"
        )

    def __getattr__(cls, name):
        if name.startswith("__"):
            raise AttributeError(name)
        return _mars_compat_make_stub(cls.__stub_dotted__ + "." + name)


_mars_compat_cache = {}


def _mars_compat_make_stub(dotted):
    cls = _mars_compat_cache.get(dotted)
    if cls is None:
        cls = _MarsCompatStubMeta("Stub[" + dotted + "]", (), {"__stub_dotted__": dotted})
        _mars_compat_cache[dotted] = cls
    return cls


SYMS
'''


def patch_toplevel_stubs(fi_dir, sglang_dir, dry_run):
    """Append stub definitions for top-level flashinfer symbols that sglang
    imports but the installed flashinfer lacks. Idempotent (marker check)."""
    try:
        import flashinfer
    except Exception as e:
        print("cannot import flashinfer: %s" % e, flush=True)
        return 0
    syms = collect_toplevel_syms(sglang_dir)
    missing = sorted(s for s in syms
                     if not s.startswith("__") and not hasattr(flashinfer, s))
    if not missing:
        print("toplevel: no missing symbols", flush=True)
        return 0
    init_py = os.path.join(fi_dir, "__init__.py")
    src = open(init_py, encoding="utf-8").read()
    marker = "# --- mars compat: top-level symbol stubs (auto-generated) ---"
    if marker in src:
        print("toplevel: stub block already present", flush=True)
        return 0
    if dry_run:
        print("[dry] append toplevel stubs for %d symbols: %s"
              % (len(missing), ", ".join(missing[:12])), flush=True)
        return len(missing)
    assigns = "\n".join(
        '%s = _mars_compat_make_stub("flashinfer.%s")' % (s, s) for s in missing
    )
    block = _TOPLEVEL_BLOCK_TMPL.replace("SYMS", assigns)
    with open(init_py, "a", encoding="utf-8") as f:
        f.write(block)
    print("toplevel: appended stubs for %d symbols" % len(missing), flush=True)
    return len(missing)


def resolves(fi_dir, dotted):
    parts = dotted.split(".")
    assert parts[0] == "flashinfer"
    cur = fi_dir
    for i, part in enumerate(parts[1:], 1):
        py = os.path.join(cur, part + ".py")
        d = os.path.join(cur, part)
        if os.path.isdir(d):
            cur = d
        elif os.path.exists(py):
            return i == len(parts) - 1
        else:
            return False
    return True


def walk_parent(fi_dir, dotted_parts):
    """Walk flashinfer tree for parts[1:-1]; convert .py -> package when a
    .py file sits where a package directory is required. Returns the directory
    corresponding to dotted_parts[:-1] (or None if unresolvable)."""
    cur = fi_dir
    for part in dotted_parts[1:-1]:
        py = os.path.join(cur, part + ".py")
        d = os.path.join(cur, part)
        if os.path.isdir(d):
            cur = d
        elif os.path.exists(py):
            # convert py -> package
            os.makedirs(d, exist_ok=True)
            pkg_init = os.path.join(d, "__init__.py")
            os.rename(py, pkg_init)
            with open(pkg_init, "a", encoding="utf-8") as f:
                f.write("\n\n# --- mars compat: stub symbols missing from this module ---\n")
                f.write("from . import _mars_compat_stub as _mcs\n")
                f.write("def __getattr__(name):\n")
                f.write("    if name.startswith('__'):\n")
                f.write("        raise AttributeError(name)\n")
                f.write("    return _mcs.get_stub(" + repr(py_rel(d, part)) + " + '.' + name)\n")
            helper = os.path.join(d, "_mars_compat_stub.py")
            with open(helper, "w", encoding="utf-8") as f:
                f.write(_HELPER_BODY.replace("MODNAME", ".".join(dotted_parts[1:-1])))
            cur = d
        else:
            return None
    return cur


def py_rel(d, part):
    # dotted name of the converted module (for the stub name prefix)
    return None  # placeholder, replaced below


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--site-packages", default="/opt/conda/lib/python3.12/site-packages")
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args()

    sp = args.site_packages
    fi = os.path.join(sp, "flashinfer")
    sg = os.path.join(sp, "sglang")
    if not os.path.isdir(fi) or not os.path.isdir(sg):
        print("flashinfer/sglang not found under " + sp)
        return 2

    refs = collect_refs(sg)
    unresolvable = sorted(r for r in refs if not resolves(fi, r))
    print("refs=%d unresolvable=%d" % (len(refs), len(unresolvable)), flush=True)

    created = 0
    for dotted in unresolvable:
        parts = dotted.split(".")
        # walk/create intermediate dirs (converting .py -> package as needed)
        cur = fi
        ok = True
        for part in parts[1:-1]:
            py = os.path.join(cur, part + ".py")
            d = os.path.join(cur, part)
            if os.path.isdir(d):
                cur = d
            elif os.path.exists(py):
                if args.dry_run:
                    print("[dry] convert %s -> %s/__init__.py" % (py, d), flush=True)
                    ok = False
                    break
                os.makedirs(d, exist_ok=True)
                pkg_init = os.path.join(d, "__init__.py")
                # Move contents, shifting single-dot relative imports up one
                # level: the module moves flashinfer.M -> flashinfer.M.__init__,
                # so its `.xxx` (meaning flashinfer.xxx) must become `..xxx`,
                # otherwise the converted module's own relative imports break.
                with open(py, encoding="utf-8") as f:
                    _src = f.read()
                _src = re.sub(r"^(\s*)from \.(?!\.)", r"\1from ..", _src, flags=re.M)
                _src = re.sub(r"^(\s*)import \.(?!\.)", r"\1import ..", _src, flags=re.M)
                os.remove(py)
                with open(pkg_init, "w", encoding="utf-8") as f:
                    f.write(_src)
                dotted_parent = ".".join(parts[1:parts.index(part) + 1])
                with open(pkg_init, "a", encoding="utf-8") as f:
                    f.write("\n\n# --- mars compat: stub symbols missing from this module ---\n")
                    f.write("from . import _mars_compat_stub as _mcs\n")
                    f.write("def __getattr__(name):\n")
                    f.write("    if name.startswith('__'):\n")
                    f.write("        raise AttributeError(name)\n")
                    f.write("    return _mcs.get_stub(%r + '.' + name)\n" % dotted_parent)
                helper = os.path.join(d, "_mars_compat_stub.py")
                with open(helper, "w", encoding="utf-8") as f:
                    f.write(_HELPER_BODY.replace("MODNAME", dotted_parent))
                cur = d
            else:
                if args.dry_run:
                    print("[dry] mkdir %s" % d, flush=True)
                    ok = False
                    break
                os.makedirs(d, exist_ok=True)
                cur = d
        if not ok:
            continue
        leaf = parts[-1]
        leaf_py = os.path.join(cur, leaf + ".py")
        if os.path.exists(leaf_py):
            continue
        if args.dry_run:
            print("[dry] stub %s -> %s" % (dotted, leaf_py), flush=True)
            continue
        with open(leaf_py, "w", encoding="utf-8") as f:
            f.write(_STUB_BODY.replace("MODNAME", dotted))
        created += 1
        print("[stub] " + dotted, flush=True)

    # top-level symbol stubs (from flashinfer import X)
    patch_toplevel_stubs(fi, sg, args.dry_run)

    print("DONE created=%d dry_run=%s" % (created, args.dry_run), flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
