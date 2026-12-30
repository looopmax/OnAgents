#!/usr/bin/env python3
"""Export public numeric samples only. Usage: python3 tool/summarize_soak.py series.log > docs/host-soak.json"""
from __future__ import annotations

import json
from pathlib import Path
import sys


def summarize(lines):
    # Never copy log text or machine identifiers into the web-accessible file.
    rows = []
    result = None
    success = False
    for line in lines:
        if line.startswith("[local-smoke] SAMPLE "):
            if result is not None:
                raise ValueError("Sample after result")
            item = json.loads(line.split(" SAMPLE ", 1)[1])
            row = [item["elapsed_s"], item["turns"], item["restarts"]]
            row.extend(item[peer]["rss_kib"] for peer in "ABC")
            if not all(type(value) is int and value >= 0 for value in row):
                raise ValueError("Invalid sample")
            if rows and (row[0] < rows[-1][0] or row[1] <= rows[-1][1] or row[2] < rows[-1][2]):
                raise ValueError("Out-of-order sample")
            for peer in "ABC":
                queue = (item[peer][k] for k in ("waiting", "outbox", "incoming"))
                if any(type(value) is not int or value != 0 for value in queue):
                    raise ValueError("Expected drained queues at sample time")
            rows.append(row)
        elif line.startswith("[local-smoke] RESULT "):
            if result is not None:
                raise ValueError("Expected exactly one run")
            result = json.loads(line.split(" RESULT ", 1)[1])
        elif line.startswith("[local-smoke] PASS  simultaneous private chat,") and result:
            success = True
    if not success or not rows or not result or result["samples"] != len(rows):
        raise ValueError("Missing or incomplete soak result")
    if type(result["samples"]) is not int or [result["turns"], result["restarts"]] != rows[-1][1:3]:
        raise ValueError("Counters disagree with final sample")
    summary = {k: result[k] for k in ("seconds", "turns", "restarts", "p50_ms", "p95_ms")}
    if not all(type(value) is int and value >= 0 for value in summary.values()):
        raise ValueError("Invalid result")
    if summary["seconds"] < rows[-1][0] or summary["p95_ms"] < summary["p50_ms"]:
        raise ValueError("Inconsistent duration or latency")
    return {**summary, "columns": ["s", "turns", "restarts", "A_KiB", "B_KiB", "C_KiB"], "points": rows}


if __name__ == "__main__":
    with Path(sys.argv[1]).open() as stream:
        report = summarize(stream)
    # One row per sample keeps the checked-in artifact easy to review.
    print(json.dumps(report, separators=(",", ":")).replace("],[", "],\n["))
