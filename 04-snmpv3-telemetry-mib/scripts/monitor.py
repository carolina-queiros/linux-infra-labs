#!/usr/bin/env python3
"""Extra metrics for snmpd's "extend": one value per line.

1. SSH sessions (logged-in users on a pts)
2. 1-minute load average
3. available kernel entropy
"""
import os
import subprocess


def ssh_sessions() -> int:
    try:
        out = subprocess.run(["who"], capture_output=True, text=True, check=True).stdout
    except (OSError, subprocess.CalledProcessError):
        return 0
    return sum(1 for line in out.splitlines() if "pts/" in line)


def load_1m() -> float:
    try:
        return os.getloadavg()[0]
    except OSError:
        return 0.0


def entropy() -> int:
    try:
        with open("/proc/sys/kernel/random/entropy_avail") as f:
            return int(f.read().strip())
    except (OSError, ValueError):
        return 0


if __name__ == "__main__":
    print(ssh_sessions())
    print(f"{load_1m():.2f}")
    print(entropy())
