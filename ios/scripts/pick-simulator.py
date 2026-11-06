"""Print the UDID of an available iPhone simulator on the newest installed iOS runtime."""
import json
import re
import subprocess
import sys

devices = json.loads(
    subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"])
)["devices"]


def runtime_version(key):
    match = re.search(r"iOS-(\d+)-(\d+)", key)
    return tuple(int(part) for part in match.groups()) if match else (0, 0)


for runtime in sorted((k for k in devices if "iOS" in k), key=runtime_version, reverse=True):
    phones = [d for d in devices[runtime] if d["name"].startswith("iPhone")]
    pro = [d for d in phones if "Pro" in d["name"] and "Max" not in d["name"]]
    chosen = (pro or phones or [None])[0]
    if chosen:
        print(chosen["udid"])
        sys.exit(0)

sys.exit("No iPhone simulator available")
