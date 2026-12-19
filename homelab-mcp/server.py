"""Homelab MCP: the agent's only door into arroz.

A fixed set of tools over Komodo (as the non-admin `hermes` service user) and WUD
(read only). It can only pull/deploy/restart a stack as Komodo already has it:
no compose edits, no shell, so the worst case is an outage, not an escalation. Credentials stay in
this container; the caller only presents HOMELAB_MCP_TOKEN.
"""
import os
import secrets
from datetime import date
from typing import Literal

import httpx
import uvicorn
from mcp.server.fastmcp import FastMCP
from mcp.server.transport_security import TransportSecuritySettings

KOMODO = os.environ.get("KOMODO_URL", "http://komodo-core:9120")
WUD = os.environ.get("WUD_URL", "http://wud:3000")
TOKEN = os.environ["HOMELAB_MCP_TOKEN"]
komodo_headers = {"X-Api-Key": os.environ["KOMODO_API_KEY"], "X-Api-Secret": os.environ["KOMODO_API_SECRET"]}
YS = os.environ.get("YOUR_SPOTIFY_URL", "http://your_spotify_server:8080")
YS_TOKEN = os.environ.get("YOUR_SPOTIFY_PUBLIC_TOKEN", "")  # guest token: GET only
wud_auth = (os.environ["WUD_USER"], os.environ["WUD_PASSWORD"])

mcp = FastMCP(
    "homelab",
    instructions="Read-only view of the arroz homelab (Komodo stacks, WUD image updates), "
    "plus pull/deploy/restart of a Komodo stack, and the owner's Spotify listening history (read only). Nothing else on the host is reachable.",
    stateless_http=True,
    # The host is checked by the bearer token below; Nod calls us as homelab-mcp:8080.
    transport_security=TransportSecuritySettings(enable_dns_rebinding_protection=False),
)


def komodo(kind: str, type_: str, params: dict) -> object:
    r = httpx.post(f"{KOMODO}/{kind}", json={"type": type_, "params": params}, headers=komodo_headers, timeout=120)
    r.raise_for_status()
    return r.json()


@mcp.tool()
def list_stacks() -> list[dict]:
    """Every Komodo stack on arroz: state, and each service's image and whether Komodo sees a newer one."""
    return [
        {
            "stack": s["name"],
            "state": s["info"]["state"],
            "status": s["info"]["status"],
            "services": [
                {"service": v["service"], "image": v["image"], "update_available": v["update_available"]}
                for v in s["info"]["services"]
            ],
        }
        for s in komodo("read", "ListStacks", {})
    ]


@mcp.tool()
def image_updates() -> list[dict]:
    """Containers What's Up Docker reports as outdated: current tag, proposed tag and the kind of update."""
    r = httpx.get(f"{WUD}/api/containers", auth=wud_auth, timeout=30)
    r.raise_for_status()
    out = []
    for c in r.json():
        if not c.get("updateAvailable"):
            continue
        kind = c.get("updateKind") or {}
        out.append(
            {
                "container": c.get("name"),
                "image": (c.get("image") or {}).get("name"),
                "current": kind.get("localValue") or (c.get("image") or {}).get("tag", {}).get("value"),
                "proposed": kind.get("remoteValue") or (c.get("result") or {}).get("tag"),
                "kind": kind.get("kind"),  # tag or digest
                "semver": kind.get("semverDiff") if kind.get("kind") == "tag" else None,  # major / minor / patch / prerelease
            }
        )
    return out


NO_EXECUTE = {"komodo"}  # restarting Komodo from inside a Komodo call cuts its own legs off


def execute(type_: str, stack: str) -> dict:
    if stack in NO_EXECUTE:
        raise ValueError(f"{stack} is managed by hand on arroz, not through this tool.")
    u = komodo("execute", type_, {"stack": stack})
    return {"stack": stack, "action": type_, "status": u.get("status"), "success": u.get("success"), "update_id": u.get("_id", {}).get("$oid")}


@mcp.tool()
def pull_stack(stack: str) -> dict:
    """Pull the images of a Komodo stack (docker compose pull). Does not restart anything."""
    return execute("PullStack", stack)


@mcp.tool()
def deploy_stack(stack: str) -> dict:
    """Redeploy a Komodo stack (docker compose up -d) with the images and compose file it has now."""
    return execute("DeployStack", stack)


@mcp.tool()
def restart_stack(stack: str) -> dict:
    """Restart the containers of a Komodo stack."""
    return execute("RestartStack", stack)


def spotify(path: str, **params) -> object:
    if not YS_TOKEN:
        raise ValueError("YOUR_SPOTIFY_PUBLIC_TOKEN is not set in homelab-mcp/.env on arroz.")
    r = httpx.get(f"{YS}/spotify/{path}", params={**params, "token": YS_TOKEN}, timeout=60)
    if r.is_error:  # not raise_for_status(): its message carries the URL, token included
        raise ValueError(f"Your Spotify answered {r.status_code}")
    return r.json()


@mcp.tool()
def spotify_recent(limit: int = 20, offset: int = 0) -> list[dict]:
    """The owner's most recently played Spotify tracks, newest first (limit 1-20, page with offset)."""
    return [
        {
            "played_at": p["played_at"],
            "track": p["track"]["name"],
            "artists": [a["name"] for a in p["track"].get("full_artists", [])],
            "album": (p["track"].get("full_album") or {}).get("name"),
        }
        for p in spotify("gethistory", number=max(1, min(limit, 20)), offset=max(0, offset))
    ]


@mcp.tool()
def spotify_top(kind: Literal["songs", "artists", "albums"], start: date, end: date, limit: int = 10) -> list[dict]:
    """The owner's most listened songs, artists or albums between start and end (YYYY-MM-DD, end not included; limit 1-30)."""
    # every row carries a track and an album, but for artists/albums they are just the first one found
    shown = {"songs": ("track", "artist", "album"), "albums": ("album", "artist"), "artists": ("artist",)}
    rows = spotify(f"top/{kind}", start=start.isoformat(), end=end.isoformat(), nb=max(1, min(limit, 30)), offset=0)
    return [
        {
            **{k: r[k]["name"] for k in shown[kind]},
            "plays": r.get("count"),
            "minutes": round(r.get("duration_ms", 0) / 60000),
        }
        for r in rows
    ]


app = mcp.streamable_http_app()


async def guarded(scope, receive, send):
    if scope["type"] == "http":
        auth = dict(scope["headers"]).get(b"authorization", b"").decode()
        if not secrets.compare_digest(auth, f"Bearer {TOKEN}"):
            await send({"type": "http.response.start", "status": 401, "headers": [(b"content-type", b"text/plain")]})
            await send({"type": "http.response.body", "body": b"unauthorized"})
            return
    await app(scope, receive, send)


if __name__ == "__main__":
    uvicorn.run(guarded, host="0.0.0.0", port=8080, log_level="info", lifespan="on")
