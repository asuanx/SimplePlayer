"""Pick a conventional iPhone display from simctl's available devices."""
import json
import sys

def select(groups):
    available = [d for runtime in sorted(groups, reverse=True) if "iOS" in runtime
                 for d in groups[runtime] if d["name"].startswith("iPhone")]
    if not available:
        raise SystemExit("No iPhone runtime")
    preferred = next((d for d in available if d["name"] in ("iPhone 17 Pro", "iPhone 16 Pro", "iPhone 17")), available[0])
    return preferred["udid"]

if __name__ == "__main__":
    print(select(json.load(sys.stdin)["devices"]))
