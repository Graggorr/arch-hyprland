#!/usr/bin/env python3
import glob
import json
import os
import re
import subprocess
import time

INTERVAL = 0.5
HZ = os.sysconf("SC_CLK_TCK")
PAGE = os.sysconf("SC_PAGE_SIZE")


def read(path, default=""):
    try:
        with open(path) as f:
            return f.read()
    except OSError:
        return default


def cpu_times():
    out = {}
    for ln in read("/proc/stat").splitlines():
        if not ln.startswith("cpu"):
            break
        f = ln.split()
        vals = [int(x) for x in f[1:]]
        out[f[0]] = (sum(vals), vals[3] + vals[4])
    return out


def proc_times():
    out = {}
    for d in glob.glob("/proc/[0-9]*/stat"):
        s = read(d)
        if not s:
            continue
        o, c = s.find("("), s.rfind(")")
        rest = s[c + 2:].split()
        try:
            pid = d.split("/")[2]
            out[d] = (display_name(pid, s[o + 1:c]), int(rest[11]) + int(rest[12]), int(rest[21]))
        except (IndexError, ValueError):
            pass
    return out


def rapl():
    v = read("/sys/class/powercap/intel-rapl:0/energy_uj").strip()
    return int(v) if v else None


def hwmon_temp(name, label):
    for h in glob.glob("/sys/class/hwmon/hwmon*"):
        if read(h + "/name").strip() != name:
            continue
        for lab in glob.glob(h + "/temp*_label"):
            if read(lab).strip() == label:
                v = read(lab.replace("_label", "_input")).strip()
                return round(int(v) / 1000) if v else None
    return None


def gpu():
    q = "name,utilization.gpu,temperature.gpu,power.draw,power.limit,memory.used,memory.total,clocks.gr,clocks.max.gr,fan.speed"
    try:
        r = subprocess.run(["nvidia-smi", "--query-gpu=" + q, "--format=csv,noheader,nounits"],
                           capture_output=True, text=True, timeout=2)
    except (OSError, subprocess.TimeoutExpired):
        return None
    ln = r.stdout.strip().splitlines()
    if not ln:
        return None
    f = [x.strip() for x in ln[0].split(",")]

    def num(x):
        try:
            return float(x)
        except ValueError:
            return None
    return {"name": f[0].replace("NVIDIA GeForce ", ""), "util": num(f[1]), "temp": num(f[2]),
            "power": num(f[3]), "limit": num(f[4]), "vramUsed": num(f[5]), "vramTotal": num(f[6]),
            "clock": num(f[7]), "clockMax": num(f[8]), "fan": num(f[9])}


GENERIC = {"node", "node-MainThread", "python", "python3", "bash", "sh", "java", "dotnet", "electron"}


def display_name(pid, comm):
    if comm not in GENERIC:
        return comm
    args = [x for x in read(f"/proc/{pid}/cmdline").split("\0")[1:] if x and not x.startswith("-")]
    if not args:
        return comm
    a = args[-1].rstrip("/")
    if "/node_modules/" in a:
        parts = a.rsplit("/node_modules/", 1)[1].split("/")
        base = "/".join(parts[:2]) if parts[0].startswith("@") else parts[0]
    else:
        base = os.path.basename(a)
        if base in ("cli.js", "index.js", "main.js", "__main__.py"):
            base = os.path.basename(os.path.dirname(a)) or base
    return comm.split("-")[0] + " · " + base


def gpu_procs():
    try:
        r = subprocess.run(["nvidia-smi"], capture_output=True, text=True, timeout=2)
    except (OSError, subprocess.TimeoutExpired):
        return []
    agg = {}
    for ln in r.stdout.splitlines():
        m = re.match(r"\|\s+\d+\s+\S+\s+\S+\s+(\d+)\s+\S+\s+.*?(\d+)MiB\s*\|", ln)
        if not m:
            continue
        pid, mib = m.group(1), int(m.group(2))
        name = display_name(pid, read(f"/proc/{pid}/comm").strip() or pid)
        agg[name] = agg.get(name, 0) + mib
    return sorted(([k, v] for k, v in agg.items()), key=lambda x: -x[1])[:3]


def meminfo():
    m = {}
    for ln in read("/proc/meminfo").splitlines():
        k, _, v = ln.partition(":")
        m[k] = int(v.split()[0]) if v.split() else 0
    return m


def freqs():
    fs = []
    for p in glob.glob("/sys/devices/system/cpu/cpu[0-9]*/cpufreq/scaling_cur_freq"):
        v = read(p).strip()
        if v:
            fs.append(int(v) / 1000)
    return fs


def main():
    c1, p1, e1, t1 = cpu_times(), proc_times(), rapl(), time.monotonic()
    time.sleep(INTERVAL)
    c2, p2, e2, t2 = cpu_times(), proc_times(), rapl(), time.monotonic()
    dt = t2 - t1

    cores = []
    total_pct = 0
    for k in c2:
        if k not in c1:
            continue
        dtot = c2[k][0] - c1[k][0]
        didle = c2[k][1] - c1[k][1]
        u = max(0.0, min(1.0, (dtot - didle) / dtot)) if dtot > 0 else 0.0
        if k == "cpu":
            total_pct = u
        else:
            cores.append((int(k[3:]), u))
    cores.sort()
    ncpu = max(1, len(cores))

    agg = {}
    for k, (name, ticks, _) in p2.items():
        if k in p1:
            d = ticks - p1[k][1]
            if d > 0:
                agg[name] = agg.get(name, 0) + d
    top_cpu = sorted(agg.items(), key=lambda x: -x[1])[:4]
    top_cpu = [[n, d / HZ / dt / ncpu] for n, d in top_cpu]

    rss = {}
    for name, _, pages in p2.values():
        rss[name] = rss.get(name, 0) + pages * PAGE
    top_mem = sorted(rss.items(), key=lambda x: -x[1])[:4]

    watts = None
    if e1 is not None and e2 is not None and e2 >= e1:
        watts = (e2 - e1) / 1e6 / dt

    fs = freqs()
    m = meminfo()
    model = ""
    for ln in read("/proc/cpuinfo").splitlines():
        if ln.startswith("model name"):
            model = ln.split(":", 1)[1].strip().replace("(R)", "").replace("(TM)", "").replace(" CPU", "")
            model = model.replace("13th Gen Intel Core ", "Intel ")
            break
    la = read("/proc/loadavg").split()

    print(json.dumps({
        "cpu": {
            "model": model, "usage": total_pct,
            "temp": hwmon_temp("coretemp", "Package id 0"),
            "mhz": sum(fs) / len(fs) if fs else None, "mhzMax": max(fs) if fs else None,
            "watts": watts, "load": la[:3],
            "procs": len(p2), "top": top_cpu,
        },
        "mem": {
            "total": m.get("MemTotal", 0) * 1024, "avail": m.get("MemAvailable", 0) * 1024,
            "cache": (m.get("Cached", 0) + m.get("Buffers", 0)) * 1024,
            "swapTotal": m.get("SwapTotal", 0) * 1024, "swapFree": m.get("SwapFree", 0) * 1024,
            "top": top_mem,
        },
        "gpu": gpu(), "gpuTop": gpu_procs(),
    }))


if __name__ == "__main__":
    main()
