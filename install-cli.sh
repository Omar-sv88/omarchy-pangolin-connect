#!/bin/sh
# Installs the latest official pangolin CLI release into /usr/local/bin. The
# version and checksum come from Pangolin's release API, as in their desktop
# app's installer. Later updates: sudo pangolin update
set -eu
case $(uname -m) in
  x86_64) arch=amd64 ;;
  aarch64) arch=arm64 ;;
  *) echo "Unsupported architecture $(uname -m); see https://github.com/fosrl/cli/releases" >&2; exit 1 ;;
esac
release=$(curl -fsS --proto '=https' --max-time 30 --max-filesize 1048576 \
  https://api.fossorial.io/api/v1/versions/cli) || { echo "Could not look up the latest version." >&2; exit 1; }
version=$(printf '%s' "$release" | jq -r '.data.latestVersion // ""')
sum=$(printf '%s' "$release" | jq -r --arg a "pangolin-cli_linux_$arch" '.data.assetDigests[$a] // "" | ltrimstr("sha256:")')
# Both end up in a URL or a comparison: accept only the expected shapes.
printf '%s' "$version" | grep -Eqx '[0-9A-Za-z.+-]+' || { echo "Unexpected version from the release API." >&2; exit 1; }
printf '%s' "$sum" | grep -Eqx '[0-9a-f]{64}' || { echo "No checksum for this release, nothing installed." >&2; exit 1; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
echo "Downloading pangolin $version..."
curl -fSL --proto '=https' --max-time 300 -o "$tmp/pangolin" \
  "https://github.com/fosrl/cli/releases/download/$version/pangolin-cli_linux_$arch"
echo "$sum  $tmp/pangolin" | sha256sum -c - >/dev/null || { echo "Checksum mismatch, nothing installed." >&2; exit 1; }
echo "Checksum verified."
# The override is for trying the script without touching the system.
if [ -n "${PANGOLIN_DEST:-}" ]; then
  install -m 0755 "$tmp/pangolin" "$PANGOLIN_DEST"
else
  sudo install -m 0755 "$tmp/pangolin" /usr/local/bin/pangolin
fi
echo "Installed."
