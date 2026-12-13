#!/usr/bin/env python3
"""Nubify Live Spaces: server health report.

Runs on the Oracle Cloud server, once a minute (cron).
Sends the server's processor (CPU), memory (RAM), network
and uptime numbers to the Cloud Function huddleServerHealth,
which adds LiveKit's room and participant counts and saves
them for the admin dashboard and the "server busy" check.

The report is signed with your LiveKit API secret
(HMAC-SHA256), so nobody else can send fake numbers.
Only Python's standard library is used: nothing to install.

Settings come from /etc/nubify-health.env:
    HEALTH_URL=https://...huddleServerHealth...
    LIVEKIT_API_SECRET=...
"""

import hashlib
import hmac
import json
import os
import socket
import time
import urllib.request

ENV_FILE = "/etc/nubify-health.env"
STATE_FILE = "/var/tmp/nubify-health-state.json"


def read_env(path):
    values = {}
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith("#") and "=" in line:
                key, value = line.split("=", 1)
                values[key.strip()] = value.strip()
    return values


def cpu_times():
    with open("/proc/stat", encoding="utf-8") as f:
        parts = f.readline().split()[1:]
    numbers = [int(p) for p in parts]
    idle = numbers[3] + (numbers[4] if len(numbers) > 4 else 0)
    return idle, sum(numbers)


def cpu_percent():
    idle1, total1 = cpu_times()
    time.sleep(1)
    idle2, total2 = cpu_times()
    total = total2 - total1
    return 0.0 if total <= 0 else round(100.0 * (1 - (idle2 - idle1) / total), 1)


def memory():
    info = {}
    with open("/proc/meminfo", encoding="utf-8") as f:
        for line in f:
            key, value = line.split(":", 1)
            info[key] = int(value.split()[0])  # kB
    total = info.get("MemTotal", 0)
    available = info.get("MemAvailable", 0)
    used = total - available
    percent = 0.0 if total == 0 else round(100.0 * used / total, 1)
    return percent, round(used / 1024), round(total / 1024)


def network_bytes():
    rx = tx = 0
    with open("/proc/net/dev", encoding="utf-8") as f:
        for line in f.readlines()[2:]:
            name, data = line.split(":", 1)
            name = name.strip()
            if name == "lo" or name.startswith(("docker", "br-", "veth")):
                continue
            fields = data.split()
            rx += int(fields[0])
            tx += int(fields[8])
    return rx, tx


def network_kbps(now):
    rx, tx = network_bytes()
    previous = {}
    try:
        with open(STATE_FILE, encoding="utf-8") as f:
            previous = json.load(f)
    except (OSError, ValueError):
        pass
    with open(STATE_FILE, "w", encoding="utf-8") as f:
        json.dump({"rx": rx, "tx": tx, "at": now}, f)
    seconds = now - previous.get("at", now)
    if seconds <= 0 or "rx" not in previous:
        return 0.0, 0.0
    to_kbps = lambda delta: round(max(0, delta) * 8 / 1000 / seconds, 1)
    return to_kbps(rx - previous["rx"]), to_kbps(tx - previous["tx"])


def uptime_seconds():
    with open("/proc/uptime", encoding="utf-8") as f:
        return int(float(f.read().split()[0]))


def livekit_up():
    try:
        with socket.create_connection(("127.0.0.1", 7880), timeout=3):
            return True
    except OSError:
        return False


def main():
    env = read_env(ENV_FILE)
    now = time.time()
    ram_percent, ram_used, ram_total = memory()
    net_in, net_out = network_kbps(now)
    report = {
        "cpuPercent": cpu_percent(),
        "ramPercent": ram_percent,
        "ramUsedMb": ram_used,
        "ramTotalMb": ram_total,
        "netInKbps": net_in,
        "netOutKbps": net_out,
        "uptimeSeconds": uptime_seconds(),
        "livekitUp": livekit_up(),
        "sentAtMs": int(time.time() * 1000),
    }
    body = json.dumps(report).encode("utf-8")
    signature = hmac.new(env["LIVEKIT_API_SECRET"].encode("utf-8"), body, hashlib.sha256).hexdigest()
    request = urllib.request.Request(
        env["HEALTH_URL"],
        data=body,
        method="POST",
        headers={"Content-Type": "application/json", "X-Nubify-Signature": "sha256=" + signature},
    )
    with urllib.request.urlopen(request, timeout=20) as response:
        response.read()


if __name__ == "__main__":
    main()
