#!/bin/sh
# Installs the official pangolin CLI release into /usr/local/bin. The version
# and its checksums are pinned here, so what runs as root is what was reviewed
# with this plugin.
set -eu
version=0.24.3
case $(uname -m) in
  x86_64) arch=amd64; sum=7b048b3fb0d39a9b942ab5529a872820680a98c31374371c88972e0248b7f383 ;;
  aarch64) arch=arm64; sum=1a84d14e9d55c28f00e7338ba856affe7e79a5fb3766875ce60287b04d379c6e ;;
  *) echo "No pinned build for $(uname -m); see https://github.com/fosrl/cli/releases" >&2; exit 1 ;;
esac
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
echo "Downloading pangolin $version..."
curl -fSL --proto '=https' --max-time 300 --max-filesize 104857600 \
  -o "$tmp/pangolin" \
  "https://github.com/fosrl/cli/releases/download/$version/pangolin-cli_linux_$arch"
echo "$sum  $tmp/pangolin" | sha256sum -c - >/dev/null || { echo "Checksum mismatch, nothing installed." >&2; exit 1; }
echo "Checksum verified."
# Root installs from what it reads on stdin and checks that copy itself: the
# download sits in your own temporary directory, where it could be swapped while
# sudo waits for the password.
# The override is for trying the script without touching the system.
dest=${PANGOLIN_DEST:-/usr/local/bin/pangolin}
as_root=sudo
[ -z "${PANGOLIN_DEST:-}" ] || as_root=env
$as_root sh -c '
  set -eu
  dest=$1 sum=$2
  if [ -e "$dest" ] || [ -L "$dest" ]; then
    [ -f "$dest" ] && [ ! -L "$dest" ] || { echo "$dest is not a plain file; nothing installed." >&2; exit 1; }
  fi
  staged=$(mktemp "$(dirname "$dest")/.pangolin.XXXXXX")
  trap "rm -f \"$staged\"" EXIT
  cat > "$staged"
  echo "$sum  $staged" | sha256sum -c - >/dev/null || { echo "Checksum mismatch, nothing installed." >&2; exit 1; }
  chmod 0755 "$staged"
  mv -fT "$staged" "$dest"
' sh "$dest" "$sum" < "$tmp/pangolin"
echo "Installed."
