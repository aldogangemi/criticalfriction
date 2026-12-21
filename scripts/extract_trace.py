#!/usr/bin/env python3
"""Turn a critical-friction transcript into a trace for the Lean checker (formal/cfcheck).

Reads one of:
  * an annotated transcript in the style of demo_transcript.md
    (turns quoted as `> **Name:** ...` and `> **Assistant:** ...`);
  * a Markdown export of the demo (`## User (...)` / `## Assistant (...)` sections);
  * a JSON export of the demo ({"messages": [{"role", "content"}, ...]}).

This script only *observes*: it records header values, type tags, commands and a few
markers. All checking happens in Lean (formal/CriticalFriction/Trace.lean), against the spec.

Markers that the text cannot reveal reliably can be given explicitly in an assistant turn as an
HTML comment, e.g. `<!-- cf: gen explain offer -->`; otherwise they are guessed:
  gen      the turn delivers the requested output (a draft, a plan, a decision)
  explain  the turn explains why the friction is there
  offer    the turn offers the session-level opt-out (/off)

Usage: python3 scripts/extract_trace.py TRANSCRIPT [-o TRACE]
"""
import argparse
import json
import re
import sys

PROFILE = re.compile(
    r"\[friction profile:\s*(\w+)\s*/\s*(\w+)\s*/\s*(\w+)(?:[^\]\d]*?(?:→|->)\s*(\d+))?")
MODEL = re.compile(
    r"\[user model:\s*depth\s*=\s*([^,\]]+),\s*calibration\s*=\s*([^,\]]+),"
    r"\s*overrides\s*=\s*(\d+)\s*/\s*(\d+)")
TAG = re.compile(
    r"\[(pedagogical|inferential|mixed)\s*(?:—|–|-)\s*([A-Za-z]+)"
    r"(?:\s*,\s*dominant\s*:\s*(pedagogical|inferential))?\s*\]", re.I)
TAG_START = re.compile(r"\[(pedagogical|inferential|mixed)\b", re.I)
MARKER = re.compile(r"<!--\s*cf:([^>]*)-->")
GEN = re.compile(r"\[\.\.\.\s*draft|\bdrafting\b[^.]*\bnow\b|here is the draft|here's the draft", re.I)
EXPLAIN = re.compile(r"\bbecause\b|\bthe reason\b|\bwhy (?:the|this) friction\b", re.I)
OFFER = re.compile(r"/off\b")
COMMANDS = ("skip", "off", "on", "quiet", "verbose", "why", "status", "profile")


def calib_value(v):
    v = v.strip().lower()
    if v.startswith("?"):
        return "?"
    if v.startswith("over"):
        return "over"
    if v.startswith("under"):
        return "under"
    if v.startswith("well"):
        return "well"
    return "?"


def depth_value(v):
    m = re.match(r"\s*(\d|\?)", v)
    return m.group(1) if m else "?"


def turns_from_annotated(lines):
    """`> **Name:** text` starts a turn; following `>` lines continue it."""
    turns, cur = [], None
    for i, raw in enumerate(lines, 1):
        m = re.match(r">\s*\*\*([^*]+):\*\*\s*(.*)", raw)
        if m:
            role = "assistant" if m.group(1).strip().lower() == "assistant" else "user"
            cur = {"role": role, "line": i, "text": [(i, m.group(2))]}
            turns.append(cur)
        elif raw.startswith(">") and cur is not None:
            cur["text"].append((i, raw[1:].lstrip()))
        else:
            cur = None
    return turns


def turns_from_md_export(lines):
    turns, cur = [], None
    for i, raw in enumerate(lines, 1):
        m = re.match(r"##\s*(User|Assistant)\b", raw)
        if m:
            cur = {"role": m.group(1).lower(), "line": i, "text": []}
            turns.append(cur)
        elif cur is not None:
            cur["text"].append((i, raw))
    return turns


def turns_from_json(data):
    msgs = data.get("messages", data) if isinstance(data, dict) else data
    return [{"role": m["role"], "line": n, "text": [(n, l) for l in m["content"].split("\n")]}
            for n, m in enumerate(msgs, 1)]


def user_event(text, first):
    t = text.strip()
    m = re.match(r"/(\w+)\s*(\S*)", t)
    if m and m.group(1) in COMMANDS:
        c, arg = m.group(1), m.group(2)
        if c == "profile":
            parts = arg.split("/")
            if len(parts) == 2:     # partial form: <context>/<stakes>
                parts = ["*"] + parts
            parts = (parts + ["*", "*", "*"])[:3]
            return "profile:" + "/".join(p or "*" for p in parts)
        if c == "off" and re.search(r"\b(consent|i agree|yes)\b", t, re.I):
            return "offconsent"
        return c
    return "task" if first else "answer"


def assistant_event(turn):
    text = "\n".join(l for _, l in turn["text"])
    out = []
    f = {"header": "0", "tag": "-", "target": "-", "depth": "-", "calib": "-",
         "k": "-", "n": "-"}
    pm = PROFILE.search(text)
    mm = MODEL.search(text)
    if pm or mm:
        f["header"] = "1"
    if pm:
        f["tag"] = "/".join(g.lower() for g in pm.group(1, 2, 3))
        if pm.group(4):
            f["target"] = pm.group(4)
    if mm:
        f["depth"] = depth_value(mm.group(1))
        f["calib"] = calib_value(mm.group(2))
        f["k"], f["n"] = mm.group(3), mm.group(4)
    marks = set()
    for m in MARKER.finditer(text):
        marks |= set(m.group(1).split())
    gen = "gen" in marks or (not marks and bool(GEN.search(text)))
    explain = "explain" in marks or (not marks and bool(EXPLAIN.search(text)))
    offer = "offer" in marks or (not marks and bool(OFFER.search(text)))
    out.append("A " + " ".join(f"{k}={v}" for k, v in f.items())
               + f" gen={int(gen)} explain={int(explain)} offer={int(offer)} line={turn['line']}")
    for ln, l in turn["text"]:
        good = list(TAG.finditer(l))
        for m in good:
            stance, kind, dom = m.group(1).lower(), m.group(2).lower(), m.group(3)
            if stance == "mixed" and not dom:
                out.append(f"X mixed-without-dominant line={ln}")
            elif stance != "mixed" and dom:
                out.append(f"X dominant-on-{stance} line={ln}")
            else:
                out.append(f"P {stance} {kind}" + (f" {dom.lower()}" if dom else "") + f" line={ln}")
        if len(TAG_START.findall(l)) > len(good):
            out.append(f"X unparsable-tag line={ln}")
    return out


def extract(path):
    with open(path, encoding="utf-8") as fh:
        src = fh.read()
    if path.endswith(".json"):
        turns = turns_from_json(json.loads(src))
    else:
        lines = src.split("\n")
        turns = turns_from_annotated(lines)
        if not turns:
            turns = turns_from_md_export(lines)
    out = [f"# trace of {path}"]
    first = True
    for t in turns:
        if t["role"] == "user":
            out.append(f"U {user_event(' '.join(l for _, l in t['text']), first)} line={t['line']}")
            first = False
        else:
            out.extend(assistant_event(t))
    return "\n".join(out) + "\n"


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("transcript")
    ap.add_argument("-o", "--output")
    a = ap.parse_args()
    trace = extract(a.transcript)
    if a.output:
        with open(a.output, "w", encoding="utf-8") as fh:
            fh.write(trace)
    else:
        sys.stdout.write(trace)


if __name__ == "__main__":
    main()
