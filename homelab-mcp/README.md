# homelab-mcp

The agent's only door into the homelab, as an MCP server for [Nod](../nod). It
replaces Hermes' `agent-gw:8080` routes with a fixed set of tools:

| Tool | What |
|---|---|
| `list_stacks` | Komodo stacks, state, images, `update_available` |
| `image_updates` | What WUD reports as outdated (current → proposed, digest/patch/minor/major) |
| `pull_stack`, `deploy_stack`, `restart_stack` | Komodo `PullStack` / `DeployStack` / `RestartStack` |
| `spotify_recent`, `spotify_top` | Listening history from Your Spotify, with its read-only public token |

- Credentials (Komodo service user `hermes`, WUD user `nod`) live in `.env` here, never in Nod.
- It can only run a stack as Komodo already has it (no compose edits), and never on `komodo` itself.
- Callers must send `Authorization: Bearer $HOMELAB_MCP_TOKEN`. Nod's browser shares the `agent` network, so the token is what keeps web pages out.
- No compose edits, no shell, no Docker socket. Tag bumps go through a PR on GitHub and `scripts/pull.sh`.

Nod connects to it as a custom MCP server: Apps, Connect MCP, URL `http://homelab-mcp:8080/mcp`, access token = `HOMELAB_MCP_TOKEN`.
The `homelab-update` skill Nod uses with these tools is in [SKILL.md](SKILL.md) (imported in Nod under Settings, Skills).
