#!/usr/bin/env python3
"""Prototype: time from exec to first X11 GrabPointer/GrabKeyboard request.

Usage: latency.py [--timeout SEC] [--runs N] [--target NAME] -- CMD [ARGS...]
Prints one JSON object per run.
"""
import json
import os
import re
import subprocess
import sys
import tempfile
import time

GRAB_OPS = {26: "GrabPointer", 31: "GrabKeyboard"}
TRACE = "execve,write,writev,send,sendmsg,sendto"
HEX = re.compile(r"\\x([0-9a-f]{2})")
TS = re.compile(r"^\d+ (\d\d:\d\d:\d\d\.\d+) ")
IOV_KEY = 'iov_base="'


def unhex(s):
    if not s:
        return b""
    return bytes(int(h, 16) for h in HEX.findall(s)) if "\\x" in s else bytes(s, "latin-1")


def quoted(line):
    """All `iov_base="..."` strings, or the one `write(fd, "...", n)` string."""
    out = []
    i = 0
    while True:
        j = line.find(IOV_KEY, i)
        if j < 0:
            break
        k = line.find('"', j + len(IOV_KEY))
        if k < 0:
            break
        out.append(line[j + len(IOV_KEY):k])
        i = k + 1
    if out:
        return out
    j = line.find('"')
    if j < 0:
        return []
    k = line.find('"', j + 1)
    return [line[j + 1:k]] if k > j else []


def to_ts(hms):
    h, m, s = hms.split(":")
    return int(h) * 3600 + int(m) * 60 + float(s)


def walk(data):
    """Yield (opcode, offset) for each request header from a batch start."""
    i = 0
    n = len(data)
    while i + 4 <= n:
        op = data[i]
        units = data[i + 2] | (data[i + 3] << 8)
        size = units * 4 if units else 4
        yield op, i
        if i + size > n:
            return
        i += size


def parse(path, target):
    t_exec = None
    t_x = None
    t_grab = None
    with open(path, "r", errors="replace") as f:
        for line in f:
            if "execve(" in line and t_exec is None:
                m = TS.match(line)
                if not m:
                    continue
                j = line.find('execve("')
                k = line.find('"', j + 8)
                prog = unhex(line[j + 8:k]).decode("latin-1")
                if os.path.basename(prog) == target:
                    t_exec = to_ts(m.group(1))
                continue
            if t_exec is None or not any(c in line for c in ("write(", "writev(", "send(", "sendmsg(", "sendto(")):
                continue
            m = TS.match(line)
            if not m:
                continue
            ts = to_ts(m.group(1))
            data = b"".join(unhex(s) for s in quoted(line))
            if len(data) < 4:
                continue
            units = data[2] | (data[3] << 8)
            if units * 4 > len(data) and units != 0:
                continue  # not a complete X request batch
            if t_x is None:
                t_x = ts
            for op, off in walk(data):
                if op in GRAB_OPS and t_grab is None:
                    t_grab = ts
            if t_grab is not None:
                break
    return t_exec, t_x, t_grab


def run(cmd, timeout, workdir, target=None):
    fd, out = tempfile.mkstemp(prefix="latency-trace-", suffix=".txt", dir=workdir)
    os.close(fd)
    full = ["strace", "-f", "-tt", "-e", "trace=" + TRACE, "-s", "4096", "-xx", "-o", out]
    full += ["timeout", "-k", "0.5", str(timeout)] + cmd
    t0 = time.monotonic_ns()
    subprocess.run(full, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    wall = (time.monotonic_ns() - t0) / 1e6
    t_exec, t_x, t_grab = parse(out, target or os.path.basename(cmd[0]))
    os.unlink(out)
    ms = lambda a, b: None if a is None or b is None else round((b - a) * 1000, 2)
    return {
        "cmd": os.path.basename(cmd[0]),
        "exec_to_x_ms": ms(t_exec, t_x),
        "exec_to_grab_ms": ms(t_exec, t_grab),
        "traced_wall_ms": round(wall, 1),
    }


def main():
    args = sys.argv[1:]
    timeout = 1.5
    runs = 1
    target = None
    while args and args[0] != "--":
        if args[0] == "--timeout":
            timeout = float(args[1])
            args = args[2:]
        elif args[0] == "--runs":
            runs = int(args[1])
            args = args[2:]
        elif args[0] == "--target":
            target = args[1]
            args = args[2:]
        else:
            sys.exit(2)
    cmd = args[1:]
    workdir = os.environ.get("LATENCY_TMP", "/tmp/agent CLI/burst-probe")
    os.makedirs(workdir, exist_ok=True)
    for i in range(runs):
        print(json.dumps(run(cmd, timeout, workdir, target)), flush=True)


if __name__ == "__main__":
    main()
