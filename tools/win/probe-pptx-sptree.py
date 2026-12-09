#!/usr/bin/env python3
"""Print a PPTX slide's shape tree with each shape's geometry, in points.

# STATUS : proven (2026-12-09, decided a shipped defect)
# PLATFORM: windows | linux  (stdlib only; file paths are the only OS-specific part)
# NEEDS  : python3 + the .pptx to inspect. No office install, no third-party module.
# ANSWERS: Are these shapes the wrong SIZE or the wrong POSITION, and which container
#          transform is each one under? One line per shape: name, off, ext, chOff, chExt.
# SIDE EFFECTS: none - reads the package with zipfile and prints; writes nothing.
# USED BY: playbooks/0032, cases/2026-12-09-ppt-geometry-gate-green-render-broken/

Why this exists
---------------
"Wrong size" and "wrong position" are different bugs. If an object lands in the wrong
place but at the right size, do not read the geometry code - the geometry was computed
fine and something applied the wrong coordinate space. The tell is `off` alone being
wrong while `ext` matches the authored frame.

It also prints the container chain: a `<p:grpSp>` carries `a:off`/`a:ext` plus
`a:chOff`/`a:chExt`, and the child coordinates are interpreted *relative to chOff*.
When off == chOff the group is identity-mapped, which means a child's own `off` should
already be the absolute slide coordinate. A child that disagrees with that is either
unmapped (still carrying its source-slide coordinates) or double-mapped.

Usage
-----
  python probe-pptx-sptree.py deck.pptx                 # every slide
  python probe-pptx-sptree.py deck.pptx --slides 3-6    # a range
  python probe-pptx-sptree.py deck.pptx --only cxnSp    # just one shape class
  python probe-pptx-sptree.py deck.pptx --summary       # counts only

Reading the output
------------------
  ext is right + off is wrong   -> coordinate space (container offset, merge step)
  ext is wrong too              -> geometry/size computation
  off == chOff inside a group   -> the group is identity-mapped; children are absolute
  identical constant delta on siblings -> one container offset, not per-shape maths
"""

from __future__ import annotations

import argparse
import re
import sys
import zipfile
from xml.etree import ElementTree as ET

PML = "{http://schemas.openxmlformats.org/presentationml/2006/main}"
DML = "{http://schemas.openxmlformats.org/drawingml/2006/main}"
EMU_PER_POINT = 9525.0

SHAPE_TAGS = ("sp", "cxnSp", "grpSp", "pic", "graphicFrame", "cxnSp")
CONTAINER_TAGS = ("grpSp", "spTree")

NAME_PATHS = {
    "sp": f"{PML}nvSpPr/{PML}cNvPr",
    "cxnSp": f"{PML}nvCxnSpPr/{PML}cNvPr",
    "grpSp": f"{PML}nvGrpSpPr/{PML}cNvPr",
    "pic": f"{PML}nvPicPr/{PML}cNvPr",
    "graphicFrame": f"{PML}nvGraphicFramePr/{PML}cNvPr",
}


def local(tag: str) -> str:
    return tag.rsplit("}", 1)[-1]


def to_pt(value: str | None) -> float | str:
    if value is None:
        return "?"
    try:
        return round(float(value) / EMU_PER_POINT, 2)
    except ValueError:
        return value


def xfrm_of(el: ET.Element) -> dict[str, tuple]:
    xfrm = el.find(f"{PML}spPr/{DML}xfrm")
    if xfrm is None:
        xfrm = el.find(f"{PML}grpSpPr/{DML}xfrm")
    if xfrm is None:
        return {}
    out: dict[str, tuple] = {}
    for key, node in (
        ("off", xfrm.find(f"{DML}off")),
        ("ext", xfrm.find(f"{DML}ext")),
        ("chOff", xfrm.find(f"{DML}chOff")),
        ("chExt", xfrm.find(f"{DML}chExt")),
    ):
        if node is None:
            continue
        if key in ("off", "chOff"):
            out[key] = (to_pt(node.get("x")), to_pt(node.get("y")))
        else:
            out[key] = (to_pt(node.get("cx")), to_pt(node.get("cy")))
    return out


def name_of(el: ET.Element, kind: str) -> tuple[str | None, str | None]:
    node = el.find(NAME_PATHS.get(kind, NAME_PATHS["sp"]))
    if node is None:
        return None, None
    return node.get("name"), node.get("id")


def walk(
    el: ET.Element,
    depth: int = 0,
    only: str | None = None,
    counts: dict | None = None,
    show: bool = True,
) -> None:
    kind = local(el.tag)
    if kind in SHAPE_TAGS:
        name, sid = name_of(el, kind)
        geo = xfrm_of(el)
        if counts is not None:
            counts[kind] = counts.get(kind, 0) + 1
        if show and (kind == "grpSp" or only is None or kind == only):
            bits = " ".join(
                f"{key}=({val[0]},{val[1]})" if isinstance(val, tuple) else f"{key}={val}"
                for key, val in geo.items()
            )
            print(f"{'  ' * depth}<{kind}> id={sid} name={name!r} {bits}".rstrip())
        if kind in CONTAINER_TAGS:
            for child in el:
                walk(child, depth + 1, only, counts, show)
        return
    for child in el:
        walk(child, depth, only, counts, show)


def slide_numbers(spec: str | None) -> list[int] | None:
    if not spec:
        return None
    if "-" in spec:
        lo, hi = spec.split("-", 1)
        return list(range(int(lo), int(hi) + 1))
    return [int(part) for part in re.split(r"[,\s]+", spec) if part]


def main() -> int:
    ap = argparse.ArgumentParser(description="Dump a PPTX shape tree with geometry in points.")
    ap.add_argument("pptx")
    ap.add_argument("--slides", help="e.g. 3, 3-6 (default: all)")
    ap.add_argument("--only", choices=["sp", "cxnSp", "grpSp", "pic", "graphicFrame"],
                    help="print only this shape class (counts stay complete)")
    ap.add_argument("--summary", action="store_true", help="print per-slide counts only")
    args = ap.parse_args()

    wanted = slide_numbers(args.slides)
    try:
        package = zipfile.ZipFile(args.pptx)
    except (OSError, zipfile.BadZipFile) as exc:
        print(f"cannot open {args.pptx}: {exc}", file=sys.stderr)
        return 2

    with package:
        names = [n for n in package.namelist() if re.fullmatch(r"ppt/slides/slide\d+\.xml", n)]
        names.sort(key=lambda n: int(re.search(r"(\d+)", n.rsplit("/", 1)[-1]).group(1)))
        if not names:
            print("no ppt/slides/slide*.xml in package", file=sys.stderr)
            return 1

        for name in names:
            number = int(re.search(r"(\d+)", name.rsplit("/", 1)[-1]).group(1))
            if wanted and number not in wanted:
                continue
            root = ET.fromstring(package.read(name))
            tree = root.find(f"{PML}cSld/{PML}spTree")
            if tree is None:
                print(f"slide {number}: no spTree")
                continue
            counts: dict[str, int] = {}
            if not args.summary:
                print(f"\n===== slide {number} =====")
            walk(tree, 0, args.only, counts, show=not args.summary)
            if args.summary or args.only:
                rendered = " ".join(f"{k}={counts.get(k, 0)}" for k in
                                    ("sp", "cxnSp", "grpSp", "pic", "graphicFrame"))
                print(f"slide {number}: {rendered}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
