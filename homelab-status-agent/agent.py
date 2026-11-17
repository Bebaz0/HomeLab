#!/usr/bin/env python3
"""homelab-status-agent: every 30 s, Netdata + Komodo -> POST to the status worker.

Stdlib only. Flags: --dry-run (collect, print payload, exit), --selftest (asserts).
"""
import ipaddress
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request
from urllib.parse import urlsplit

HOST = "arroz"
INTERVAL = 30
TIMEOUT = 10
MAX_BACKOFF = 300
SLOW_RETRY = 300  # after 401/422: our bug, don't hammer the worker
OK_FILE = "/tmp/last_ok"
SERVICES_FILE = os.environ.get("SERVICES_FILE", "/app/services.yaml")
MIB, GIB = 2**20, 2**30
MAX_BYTES = 2**53 - 1
TEN_YEARS = 10 * 365 * 24 * 3600
STATUSES = {"up", "down", "degraded"}
PRIVATE_SUFFIXES = (".homelab", ".ts.net", ".local", ".lan", ".internal", ".home.arpa")


def log(level, msg, **kw):
    print(json.dumps({"ts": round(time.time(), 3), "level": level, "msg": msg, **kw}), flush=True)


def env(name):
    return os.environ.get(name, "").strip().rstrip("/") if name.endswith("_URL") else os.environ.get(name, "").strip()


def http_json(url, body=None, headers=None):
    req = urllib.request.Request(
        url,
        data=None if body is None else json.dumps(body).encode(),
        headers={"Content-Type": "application/json", "User-Agent": "homelab-status-agent", **(headers or {})},
    )
    with urllib.request.urlopen(req, timeout=TIMEOUT) as r:
        return json.load(r)


# ---------- allowlist ----------

def public_https(url):
    """True only for https URLs on a public DNS name (no IPs, no internal suffixes)."""
    try:
        u = urlsplit(url)
    except ValueError:
        return False
    host = (u.hostname or "").lower()
    if u.scheme != "https" or "." not in host or host.endswith(PRIVATE_SUFFIXES):
        return False
    try:
        ipaddress.ip_address(host)
        return False
    except ValueError:
        return True


def parse_services(text):
    """Parse the flat subset of YAML used by services.yaml. Anything else is an error.

    ponytail: hand-rolled because stdlib has no YAML; swap for json if the format grows.
    """
    out, seen = [], False
    for n, raw in enumerate(text.splitlines(), 1):
        line = re.sub(r"(^|\s)#.*$", "", raw).rstrip()
        if not line:
            continue
        if line == "services:":
            seen = True
            continue
        m = re.fullmatch(r"\s+(- )?([a-z_]+):\s*(.*)", line)
        if not seen or not m:
            raise ValueError(f"services.yaml:{n}: formato não suportado")
        dash, key, val = m.groups()
        if dash:
            out.append({})
        elif not out:
            raise ValueError(f"services.yaml:{n}: chave fora de um item")
        out[-1][key] = val.strip().strip("\"'")
    if len(out) > 20:
        raise ValueError("services.yaml: máximo 20 serviços")
    for i, s in enumerate(out):
        if set(s) - {"name", "container", "url"} or not s.get("name") or not s.get("container"):
            raise ValueError(f"services.yaml item {i}: precisa de name e container, só aceita name/container/url")
        if len(s["name"]) > 40:
            raise ValueError(f"services.yaml item {i}: name > 40 chars")
        if "url" in s and not public_https(s["url"]):
            raise ValueError(f"services.yaml item {i}: url tem de ser https público")
    return out


def service_status(c):
    """Komodo ContainerListItem (or None) -> up | degraded | down."""
    if c is None:
        return "down"
    state, status = c.get("state"), c.get("status") or ""
    if state == "restarting":
        return "degraded"
    if state != "running":
        return "down"
    # Docker status text: "Up 2h", "Up 2h (healthy)", "(unhealthy)", "(health: starting)"
    if "health" not in status or "(healthy)" in status:
        return "up"
    return "degraded"


# ---------- collection ----------

def nd(chart, after=-1):
    d = http_json(f"{env('NETDATA_URL')}/api/v1/data?chart={chart}&after={after}&points=1&group=average&format=json")
    return {k: float(v) for k, v in zip(d["labels"][1:], d["data"][0][1:])}


def collect(services):
    p, errors = {"version": 1, "host": HOST}, []

    def get(name, fn):
        try:
            return fn()
        except Exception as e:  # one failing source must not kill the cycle
            errors.append(f"{name}: {type(e).__name__}: {e}")
            return None

    info = get("netdata.info", lambda: http_json(f"{env('NETDATA_URL')}/api/v1/info"))
    if (v := get("system.uptime", lambda: int(nd("system.uptime")["uptime"]))) is not None:
        p["uptime_seconds"] = v
    # system.cpu dims are already % of all cores (idle excluded); 30 s average
    if (v := get("system.cpu", lambda: round(min(100.0, max(0.0, sum(nd("system.cpu", -30).values()))), 2))) is not None:
        p["cpu"] = {"percent": v}
        if info and info.get("cores_total"):
            p["cpu"]["cores"] = int(info["cores_total"])
    if info and (v := get("system.ram", lambda: int(nd("system.ram")["used"] * MIB))) is not None:
        p["memory"] = {"used_bytes": v, "total_bytes": int(info["ram_total"])}
    if (d := get("disk_space./", lambda: nd("disk_space./"))) is not None:
        p["disk"] = {"used_bytes": int(d["used"] * GIB), "total_bytes": int(sum(d.values()) * GIB)}
    if (v := get("system.load", lambda: nd("system.load"))) is not None:
        p["load"] = [round(v[k], 2) for k in ("load1", "load5", "load15")]

    items = get("komodo", lambda: http_json(
        f"{env('KOMODO_URL')}/read",
        {"type": "ListAllContainers", "params": {"limit": 0}},  # limit 0 = all; default pages at 30
        {"X-Api-Key": env("KOMODO_API_KEY"), "X-Api-Secret": env("KOMODO_API_SECRET")},
    ))
    if items == []:
        # a key without Read on the server gets [] instead of an error; never report 0/0 as truth
        errors.append("komodo: 0 containers visíveis (a API key tem Read no server?)")
    elif isinstance(items, list):
        p["containers"] = {"running": sum(c.get("state") == "running" for c in items), "total": len(items)}
        by_name = {c.get("name"): c for c in items}
        p["services"] = [
            {"name": s["name"], "status": service_status(by_name.get(s["container"])), **({"url": s["url"]} if "url" in s else {})}
            for s in services
        ]
    elif items is not None:
        errors.append(f"komodo: resposta inesperada ({type(items).__name__})")
    return p, errors


# ---------- validation (mirror of the worker's schema.ts) ----------

def _num(v, path, lo, hi, integer=False):
    if isinstance(v, bool) or not isinstance(v, (int, float)) or v != v or v in (float("inf"), float("-inf")):
        raise ValueError(f"{path}: esperava número")
    if integer and not float(v).is_integer():
        raise ValueError(f"{path}: esperava inteiro")
    if not lo <= v <= hi:
        raise ValueError(f"{path}: fora do intervalo [{lo}, {hi}]")
    return v


def _obj(v, path):
    if not isinstance(v, dict):
        raise ValueError(f"{path}: esperava objeto")
    return v


def validate(p):
    if p.get("version") != 1:
        raise ValueError("version: só 1")
    if not isinstance(p.get("host"), str) or not re.fullmatch(r"[A-Za-z0-9._-]{1,32}", p["host"]):
        raise ValueError("host: formato inválido")
    _num(p.get("uptime_seconds"), "uptime_seconds", 0, TEN_YEARS)
    cpu = _obj(p.get("cpu"), "cpu")
    _num(cpu.get("percent"), "cpu.percent", 0, 100)
    if "cores" in cpu:
        _num(cpu["cores"], "cpu.cores", 1, 1024, True)
    for k in ("memory", "disk"):
        o = _obj(p.get(k), k)
        total = _num(o.get("total_bytes"), f"{k}.total_bytes", 1, MAX_BYTES, True)
        used = _num(o.get("used_bytes"), f"{k}.used_bytes", 0, MAX_BYTES, True)
        if used > total:
            raise ValueError(f"{k}: used_bytes > total_bytes")
    c = _obj(p.get("containers"), "containers")
    if _num(c.get("running"), "containers.running", 0, 10_000, True) > _num(c.get("total"), "containers.total", 0, 10_000, True):
        raise ValueError("containers: running > total")
    if "load" in p:
        if not isinstance(p["load"], list) or len(p["load"]) != 3:
            raise ValueError("load: esperava 3 números")
        for i, x in enumerate(p["load"]):
            _num(x, f"load[{i}]", 0, 10_000)
    if "services" in p:
        if not isinstance(p["services"], list) or len(p["services"]) > 20:
            raise ValueError("services: array com no máximo 20")
        for i, s in enumerate(p["services"]):
            _obj(s, f"services[{i}]")
            if not isinstance(s.get("name"), str) or not 1 <= len(s["name"].strip()) <= 40:
                raise ValueError(f"services[{i}].name: 1..40 chars")
            if s.get("status") not in STATUSES:
                raise ValueError(f"services[{i}].status: up|down|degraded")
            if "url" in s and not (isinstance(s["url"], str) and len(s["url"]) <= 200 and public_https(s["url"])):
                raise ValueError(f"services[{i}].url: só https público")
    if len(json.dumps(p, separators=(",", ":")).encode()) > 16 * 1024:
        raise ValueError("body > 16 KB")


# ---------- sending ----------

def send(p, backoff):
    """POST once. Returns (seconds to wait before next cycle, new backoff)."""
    req = urllib.request.Request(
        env("INGEST_URL"),
        data=json.dumps(p, separators=(",", ":")).encode(),
        method="POST",
        headers={
            "Authorization": f"Bearer {env('INGEST_TOKEN')}",
            "Content-Type": "application/json",
            "User-Agent": "homelab-status-agent",
        },
    )
    retry_after, body = None, ""
    try:
        with urllib.request.urlopen(req, timeout=TIMEOUT) as r:
            code = r.status
    except urllib.error.HTTPError as e:
        code, retry_after = e.code, e.headers.get("Retry-After")
        body = e.read(500).decode("utf-8", "replace")
    except (urllib.error.URLError, OSError) as e:  # never includes the token
        code, body = None, f"{type(e).__name__}: {e}"

    if code is not None and 200 <= code < 300:
        with open(OK_FILE, "w") as f:
            f.write(str(time.time()))
        log("info", "sent", status=code)
        return INTERVAL, 0
    if code == 429:
        wait = int(retry_after) if (retry_after or "").isdigit() else 60
        log("warn", "rate limited", status=429, retry_after=wait)
        return max(15, wait), backoff
    if code is None or code >= 500:
        backoff = min(MAX_BACKOFF, max(INTERVAL, backoff * 2))
        log("error", "send failed, backing off", status=code, error=body, retry_in=backoff)
        return backoff, backoff
    # 401 / 422 / other 4xx: config or our bug -> loud log, slow retry
    log("error", "rejected by worker", status=code, error=body, retry_in=SLOW_RETRY)
    return SLOW_RETRY, 0


# ---------- main ----------

def main(argv):
    if "--selftest" in argv:
        return selftest()
    with open(SERVICES_FILE) as f:
        services = parse_services(f.read())

    if "--dry-run" in argv:
        p, errors = collect(services)
        for e in errors:
            log("error", "source failed", error=e)
        print(json.dumps(p, indent=2), flush=True)
        try:
            validate(p)
        except ValueError as e:
            log("error", "payload invalid", error=str(e))
            return 1
        log("info", "payload valid (dry-run, not sent)")
        return 0

    missing = [k for k in ("INGEST_URL", "INGEST_TOKEN", "NETDATA_URL", "KOMODO_URL", "KOMODO_API_KEY", "KOMODO_API_SECRET") if not env(k)]
    if missing:
        log("error", "missing env", keys=missing)
        return 1
    log("info", "started", interval=INTERVAL, services=[s["name"] for s in services])
    backoff = 0
    while True:
        start = time.monotonic()
        p, errors = collect(services)
        for e in errors:
            log("warn", "source failed", error=e)
        try:
            validate(p)
        except ValueError as e:
            log("error", "skipping cycle: invalid payload", error=str(e))
            wait = INTERVAL
        else:
            wait, backoff = send(p, backoff)
        time.sleep(max(1.0, wait - (time.monotonic() - start)))


def selftest():
    good = {
        "version": 1, "host": "arroz", "uptime_seconds": 123,
        "cpu": {"percent": 12.5, "cores": 8},
        "memory": {"used_bytes": 6, "total_bytes": 16},
        "disk": {"used_bytes": 2, "total_bytes": 3},
        "load": [0.4, 0.3, 0.2],
        "containers": {"running": 18, "total": 19},
        "services": [{"name": "afonsolima.dev", "status": "up", "url": "https://afonsolima.dev"}],
    }
    validate(good)

    def bad(**patch):
        try:
            validate({**good, **patch})
        except ValueError:
            return
        raise AssertionError(f"should fail: {patch}")

    bad(host="arroz.ts net")
    bad(cpu={"percent": 101})
    bad(cpu={"percent": True})
    bad(memory={"used_bytes": 17, "total_bytes": 16})
    bad(disk={"used_bytes": 1.5, "total_bytes": 3})
    bad(load=[1, 2])
    bad(containers={"running": 20, "total": 19})
    bad(services=[{"name": "x", "status": "ok"}])
    bad(services=[{"name": "x", "status": "up", "url": "http://afonsolima.dev"}])
    bad(services=[{"name": "x", "status": "up"}] * 21)
    bad(uptime_seconds=None)

    for url in ("https://192.168.1.10", "https://arroz.tail1234.ts.net", "https://vault.homelab", "https://localhost"):
        assert not public_https(url), url
    assert public_https("https://afonsolima.dev/x")

    assert service_status(None) == "down"
    assert service_status({"state": "exited", "status": "Exited (0)"}) == "down"
    assert service_status({"state": "restarting"}) == "degraded"
    assert service_status({"state": "running", "status": "Up 2 hours"}) == "up"
    assert service_status({"state": "running", "status": "Up 2 hours (healthy)"}) == "up"
    assert service_status({"state": "running", "status": "Up 2 hours (unhealthy)"}) == "degraded"
    assert service_status({"state": "running", "status": "Up 3 seconds (health: starting)"}) == "degraded"

    s = parse_services("# c\nservices:\n  - name: afonsolima.dev   # x\n    container: site\n    url: https://afonsolima.dev\n  - name: b\n    container: c\n")
    assert s == [{"name": "afonsolima.dev", "container": "site", "url": "https://afonsolima.dev"}, {"name": "b", "container": "c"}], s
    for txt in ("services:\n  - name: a\n", "services:\n  - name: a\n    container: b\n    ip: 1.2.3.4\n",
                "services:\n  - name: a\n    container: b\n    url: http://a.dev\n", "- name: a\n  container: b\n"):
        try:
            parse_services(txt)
        except ValueError:
            continue
        raise AssertionError(f"should fail: {txt!r}")
    print("selftest ok")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
