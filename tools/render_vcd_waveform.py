#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Render selected VCD signals into a PNG/JPEG waveform image.

This is a small deterministic renderer for evidence screenshots that does not
depend on a GUI waveform viewer.  It is used for the MMIO waveform screenshots;
the WDB/WCFG pairs remain the interactive archives.

Example:

    python tools/render_vcd_waveform.py tb_mmio.vcd out.png \
        --title "tb_mmio (VCD)" \
        --signal "tb_mmio.clk=clk" \
        --signal "tb_mmio.rst=rst" \
        --signal "tb_mmio.we=we" \
        --signal "tb_mmio.addr=addr[31:0]" \
        --signal "tb_mmio.wdata=wdata[31:0]" \
        --signal "tb_mmio.out=out[31:0]"
"""

from __future__ import annotations

import argparse
import bisect
import re
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

UNIT_NS = {
    "fs": 1e-6,
    "ps": 1e-3,
    "ns": 1.0,
    "us": 1e3,
    "ms": 1e6,
    "s": 1e9,
}


def parse_vcd(path: Path):
    """Return (signals, events, timescale_ns).

    signals maps full hierarchical name -> dict(id, width, type).
    events maps id -> sorted list of (time, raw_value).
    """
    text = path.read_text(encoding="utf-8", errors="replace")
    header, _, body = text.partition("$enddefinitions")
    m = re.search(r"(\d+)\s*(fs|ps|ns|us|ms|s)\b", header)
    timescale_ns = int(m.group(1)) * UNIT_NS[m.group(2)] if m else 1e-3

    signals = {}
    scopes = []
    id_width = {}
    for line in header.splitlines():
        line = line.strip()
        if not line:
            continue
        if line.startswith("$scope"):
            parts = line.split()
            if len(parts) >= 3:
                scopes.append(parts[2])
        elif line.startswith("$upscope"):
            if scopes:
                scopes.pop()
        elif line.startswith("$var"):
            parts = line.split()
            if len(parts) >= 5:
                vtype, width, vid, name = parts[1], int(parts[2]), parts[3], parts[4]
                full = ".".join(scopes + [name])
                signals[full] = {"id": vid, "width": width, "type": vtype}
                id_width[vid] = width

    events: dict[str, list[tuple[int, str]]] = {}
    cur_raw_time = 0
    for raw in body.splitlines():
        line = raw.strip()
        if not line or line == "$dumpvars" or line == "$dumpall" or line == "$end":
            continue
        if line.startswith("#"):
            cur_raw_time = int(line[1:])
            continue
        if line[0] in "bB":
            parts = line.split()
            if len(parts) >= 2:
                val, vid = parts[0][1:], parts[1]
                events.setdefault(vid, []).append((cur_raw_time, val))
        elif line[0] in "01xzXZ":
            val, vid = line[0], line[1:]
            events.setdefault(vid, []).append((cur_raw_time, val))
    # Convert raw timestamps to ns and drop immediate duplicate changes.
    for vid, ev in events.items():
        converted = []
        for t, v in ev:
            tn = t * timescale_ns
            if converted and converted[-1][1] == v:
                continue
            converted.append((tn, v))
        events[vid] = converted
    return signals, events, timescale_ns


def decode(raw: str, width: int) -> str:
    """Return a display string for a VCD raw value."""
    if width == 1:
        return raw.lower()
    s = raw.lower()
    if any(c not in "01" for c in s):
        return "X"
    s = s.rjust(width, "0")
    digits = (width + 3) // 4
    return f"{int(s, 2):0{digits}X}"


def value_at(events, t, width):
    """Value at or before time t (ns); unknown if no event yet."""
    times = [e[0] for e in events]
    i = bisect.bisect_right(times, t) - 1
    if i < 0:
        return "x" if width == 1 else "X"
    return decode(events[i][1], width)


def pick_font(size, bold=False):
    candidates = []
    if bold:
        candidates += [r"C:\Windows\Fonts\segoeuib.ttf", r"C:\Windows\Fonts\arialbd.ttf"]
    candidates += [r"C:\Windows\Fonts\segoeui.ttf", r"C:\Windows\Fonts\arial.ttf",
                   r"C:\Windows\Fonts\consola.ttf"]
    for c in candidates:
        try:
            return ImageFont.truetype(c, size)
        except OSError:
            continue
    return ImageFont.load_default()


def nice_tick(span_ns: float) -> float:
    target = span_ns / 12.0
    for step in (1, 2, 5, 10, 20, 25, 50, 100, 200, 500, 1000):
        if step >= target:
            return float(step)
    return 1000.0


def render(vcd_path: Path, out_path: Path, specs, title: str = "",
           width: int = 1500, row_h: int = 30):
    signals, events, _ = parse_vcd(vcd_path)
    selected = []
    for spec in specs:
        if "=" in spec:
            path, label = spec.split("=", 1)
        else:
            path, label = spec, spec.split(".")[-1]
        if path not in signals:
            raise SystemExit(f"signal not found in VCD: {path}")
        meta = signals[path]
        selected.append((path, label, meta, events.get(meta["id"], [])))

    # Simulation span: use the last change among the selected signals.
    span_raw = 0
    for _path, _label, _meta, ev in selected:
        if ev:
            span_raw = max(span_raw, ev[-1][0])
    if span_raw <= 0:
        raise SystemExit("no signal transitions found")
    start, end = 0.0, span_raw

    left = 14
    name_w = 360
    value_w = 130
    wave_x = left + name_w + value_w + 24
    wave_w = width - wave_x - left
    top = 86
    bottom = 18
    height = top + len(selected) * row_h + bottom
    img = Image.new("RGB", (width, height), (8, 8, 8))
    d = ImageDraw.Draw(img)
    font_name = pick_font(15)
    font_val = pick_font(14)
    font_axis = pick_font(12)
    font_bus = pick_font(11)
    font_title = pick_font(15, bold=True)

    green = (48, 210, 80)
    green_fill = (20, 95, 35)
    red = (235, 80, 80)
    grey = (170, 170, 170)
    grid = (70, 70, 70)
    white = (235, 235, 235)

    def tx(t):
        return wave_x + (t - start) / (end - start) * wave_w

    if title:
        d.text((left, 8), title, fill=white, font=font_title)

    # Header
    d.text((left, top - 56), "Name", fill=white, font=font_axis)
    d.text((left + name_w + 10, top - 56), "Value", fill=white, font=font_axis)
    d.text((wave_x, top - 56), "Time (ns)", fill=white, font=font_axis)

    step = nice_tick(end - start)
    t = 0.0
    while t <= end + 1e-9:
        x = tx(t)
        d.line([(x, top - 8), (x, height - bottom)], fill=grid, width=1)
        label = f"{int(round(t))} ns"
        tw = d.textlength(label, font=font_axis)
        d.text((x - tw / 2, top - 28), label, fill=white, font=font_axis)
        t += step

    # Cursor at t=0
    d.line([(tx(0), top - 8), (tx(0), height - bottom)], fill=(255, 215, 0), width=1)

    for i, (path, label, meta, ev) in enumerate(selected):
        y0 = top + i * row_h
        w = meta["width"]
        if i > 0:
            d.line([(left, y0), (width - left, y0)], fill=(40, 40, 40), width=1)
        d.text((left, y0 + 5), label, fill=white, font=font_name)
        d.text((left + name_w + 10, y0 + 6), value_at(ev, 0, w), fill=white, font=font_val)

        if not ev:
            continue
        # Close the final interval at the end of the selected span.
        pts = list(ev)
        if pts[-1][0] < end:
            pts.append((end, pts[-1][1]))
        # Ensure number of intervals includes from 0 when the first event is later.
        rendered_events = [(t, raw) for t, raw in pts if t <= end]
        if not rendered_events:
            continue
        if rendered_events[0][0] > 0:
            rendered_events.insert(0, (0.0, "x" if w == 1 else "X"))

        if w == 1:
            y_hi = y0 + 6
            y_lo = y0 + row_h - 8
            for k in range(len(rendered_events) - 1):
                t1, raw = rendered_events[k]
                t2 = rendered_events[k + 1][0]
                if t2 <= t1:
                    continue
                x1, x2 = tx(t1), tx(t2)
                val = raw.lower()
                if val == "1":
                    d.rectangle([x1, y_hi, x2, y_lo], fill=green_fill)
                    d.line([(x1, y_hi), (x2, y_hi)], fill=green, width=2)
                    d.line([(x1, y_lo), (x2, y_lo)], fill=green, width=2)
                elif val == "0":
                    d.line([(x1, y_lo), (x2, y_lo)], fill=green, width=2)
                else:
                    d.rectangle([x1, y_hi, x2, y_lo], fill=(90, 20, 20))
                    d.line([(x1, y_hi), (x2, y_hi)], fill=red, width=2)
                    d.line([(x1, y_lo), (x2, y_lo)], fill=red, width=2)
                if k > 0:
                    prev = rendered_events[k - 1][1].lower()
                    if prev != val:
                        d.line([(x1, y_hi), (x1, y_lo)], fill=green, width=2)
        else:
            y_hi = y0 + 4
            y_lo = y0 + row_h - 6
            for k in range(len(rendered_events) - 1):
                t1, raw = rendered_events[k]
                t2 = rendered_events[k + 1][0]
                if t2 <= t1:
                    continue
                x1, x2 = tx(t1), tx(t2)
                display = decode(raw, w)
                col = red if display == "X" else green
                sl = min(4.0, max(0.0, (x2 - x1) / 4.0))
                poly = [(x1 + sl, y_hi), (x2 - sl, y_hi), (x2, (y_hi + y_lo) / 2),
                        (x2 - sl, y_lo), (x1 + sl, y_lo), (x1, (y_hi + y_lo) / 2)]
                d.polygon(poly, outline=col, fill=(5, 5, 5))
                if x2 - x1 > 32:
                    tw = d.textlength(display, font=font_bus)
                    d.text(((x1 + x2) / 2 - tw / 2, y0 + 7), display, fill=white, font=font_bus)

    img.save(out_path, quality=95)
    print(f"[render] {vcd_path} -> {out_path} ({width}x{height})")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("vcd")
    ap.add_argument("out")
    ap.add_argument("--title", default="")
    ap.add_argument("--signal", action="append", required=True,
                    help="VCD path[=label], repeatable")
    ap.add_argument("--width", type=int, default=1500)
    args = ap.parse_args()
    render(Path(args.vcd), Path(args.out), args.signal, args.title, args.width)


if __name__ == "__main__":
    main()
