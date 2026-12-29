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

def compact(runtimes):
    ios = [r for r in runtimes if r.get("isAvailable") and ".iOS-" in r["identifier"]]
    for runtime in sorted(ios, key=lambda r: tuple(map(int, r["version"].split("."))), reverse=True):
        models = {d["name"]: d["identifier"] for d in runtime.get("supportedDeviceTypes", [])}
        for model in ("iPhone SE (3rd generation)", "iPhone 13 mini", "iPhone 12 mini",
                      "iPhone 16e", "iPhone 14", "iPhone 15", "iPhone 16", "iPhone 17"):
            if model in models:
                return models[model], runtime["identifier"]
    raise SystemExit("No compatible compact iPhone simulator type")


if __name__ == "__main__":
    listing = json.load(sys.stdin)
    if "--compact" in sys.argv:
        print(*compact(listing["runtimes"]))
    else:
        print(select(listing["devices"]))
