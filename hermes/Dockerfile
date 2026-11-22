FROM nousresearch/hermes-agent:v0.23.3

# Claude Code CLI for the claude-subscription-directsdk provider plugin.
# Installed as root into the image's node prefix (/opt/hermes/tools/node-*),
# so the agent cannot modify or replace it.
# The image's npm skips the package's postinstall, which is what swaps the
# bin/claude.exe stub for the native binary, so run it explicitly.
RUN npm install -g @anthropic-ai/claude-code@2.1.330 \
    && cd "$(npm prefix -g)/lib/node_modules/@anthropic-ai/claude-code" && node install.cjs \
    && npm cache clean --force \
    && ln -s "$(npm prefix -g)/bin/claude" /usr/local/bin/claude \
    && claude --version

# root-owned binary can't self-update anyway; bump the version above instead.
ENV DISABLE_AUTOUPDATER=1

# No `USER hermes` here: the s6-overlay entrypoint must start as root and
# drops to the hermes user itself (HERMES_UID/HERMES_GID).
