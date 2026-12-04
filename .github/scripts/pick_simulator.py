"""Prints "<udid> <name>" of the newest available iPhone simulator (iOS 17 or later).

Reads `xcrun simctl list devices available -j` from stdin.
"""
import json
import re
import sys

devices_by_runtime = json.load(sys.stdin)["devices"]
best = None
for runtime, devices in devices_by_runtime.items():
    match = re.search(r"iOS-(\d+)-(\d+)", runtime)
    if not match or int(match.group(1)) < 17:
        continue
    version = (int(match.group(1)), int(match.group(2)))
    for device in devices:
        if device["name"].startswith("iPhone") and (best is None or version > best[0]):
            best = (version, device["udid"], device["name"])

if best is None:
    sys.exit("No iPhone simulator with iOS 17 or later is available")
print(best[1], best[2])
