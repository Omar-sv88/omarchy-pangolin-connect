#!/bin/sh
# Run once as root: lets one user start and stop the Pangolin tunnel without a
# password, and nothing else. `setup.sh --remove` undoes it.
set -eu
unit=/etc/systemd/system/pangolin-cli.service
socket=/etc/systemd/system/pangolin-cli-socket.service
rule=/etc/polkit-1/rules.d/50-pangolin-cli.rules
marker="Managed by Pangolin Connect"

[ "$(id -u)" = 0 ] || { echo "Run with sudo." >&2; exit 1; }

# Every file written here ends in a fingerprint of the lines above it. A file
# that was edited since, or that someone else wrote, no longer matches.
fingerprint() { sha256sum | cut -d' ' -f1; }
seal() {
  sum=$(fingerprint < "$1")
  [ ${#sum} = 64 ] || return 1 # the pipe hides a failed sha256sum
  printf '%s %s %s\n' "$2" "$marker" "$sum" >> "$1"
}
# True if $1 is absent, or a root-owned regular file exactly as this script left it.
ours() {
  if [ ! -e "$1" ] && [ ! -L "$1" ]; then return 0; fi
  [ -f "$1" ] && [ ! -L "$1" ] && [ "$(stat -c %u "$1")" = 0 ] &&
    last=$(tail -n 1 "$1") &&
    [ "${last#* "$marker" }" = "$(head -n -1 "$1" | fingerprint)" ]
}
refuse() {
  echo "$1 was edited, or was not written by this version of setup.sh; nothing was changed." >&2
  echo "Check it, move it out of the way and run this again." >&2
  exit 1
}
# All three are checked before any of them is written or removed.
for file in "$unit" "$socket" "$rule"; do ours "$file" || refuse "$file"; done

if [ "${1:-}" = --remove ]; then
  if [ -f "$unit" ]; then systemctl stop pangolin-cli.service 2>/dev/null || true; fi
  rm -f "$unit" "$socket" "$rule"
  systemctl daemon-reload
  exit
fi

# True if only root can change $1 or swap it: it and every directory above it
# belong to root and are not writable by group or others (ACLs show there too).
locked() {
  part=$1
  while :; do
    [ "$(stat -c %u "$part")" = 0 ] && [ $((0$(stat -c %a "$part") & 022)) = 0 ] || return 1
    [ "$part" != / ] || return 0
    part=$(dirname "$part")
  done
}

# The service runs this as root, so it gets the resolved path of a regular file
# that only root can replace.
bin=
for path in /usr/local/bin/pangolin /usr/bin/pangolin; do
  real=$(readlink -e "$path") || continue
  if [ -f "$real" ] && [ -x "$real" ] && locked "$real"; then bin=$real; break; fi
done
[ -n "$bin" ] || { echo "Install the pangolin CLI system-wide first (/usr/local/bin), writable by root only." >&2; exit 1; }
printf '%s' "$bin" | grep -Eqx '/[A-Za-z0-9._/-]+' || { echo "Unsupported CLI path." >&2; exit 1; }

uid=${SUDO_UID:-${PKEXEC_UID:?run through sudo or pkexec}}
user=$(id -nu "$uid")
gid=$(id -g "$uid")
home=$(getent passwd "$uid" | cut -d: -f6)
printf '%s' "$user" | grep -Eqx '[a-z_][a-z0-9_-]*' || { echo "Unsupported user name." >&2; exit 1; }
printf '%s' "$home" | grep -Eqx '/[A-Za-z0-9._/-]+' || { echo "Unsupported home path." >&2; exit 1; }

# The one directory the service may write outside its own /run and /tmp. Its
# real path goes in the unit, so it must be the user's own, inside their home: a
# link to somewhere else would hand the root service write access there.
config=$(readlink -e "$home/.config/pangolin") && [ -d "$config" ] || { echo "Run 'pangolin login' first." >&2; exit 1; }
case $config in
  "$(readlink -e "$home")"/*) ;;
  *) echo "$home/.config/pangolin leads outside your home." >&2; exit 1 ;;
esac
[ "$(stat -c %u "$config")" = "$uid" ] || { echo "$config is not owned by $user." >&2; exit 1; }
printf '%s' "$config" | grep -Eqx '/[A-Za-z0-9._/-]+' || { echo "Unsupported config path." >&2; exit 1; }

# The CLI reads the account of SUDO_USER. It runs as root over files that user
# can write, so the filesystem is read-only apart from those and its own /run:
# a planted symlink cannot make it overwrite anything else.
#
# The CLI creates its control socket world-writable and unauthenticated. So the
# service gets a private /run, a directory only root and this user can enter,
# and /run/olm.sock is just a link into it. D-Bus, systemd-resolved and
# NetworkManager are bound back in for DNS. The directory and the link are made
# by a second unit, as the tunnel's own commands only see the private /run.
# Each file is completed and sealed under a temporary name beside its
# destination, then renamed over it: an interrupted run leaves every live file
# whole, old or new, so running this again works. Neither systemd nor polkit
# reads these temporary names.
new_socket= new_unit= new_rule=
trap 'rm -f $new_socket $new_unit $new_rule' EXIT
trap 'exit 1' HUP INT TERM
stage() { mktemp "${1%/*}/.pangolin-cli.XXXXXX"; }
finish() {
  seal "$1" "$2"
  chmod 644 "$1"
  sync "$1"
}
install -d /etc/polkit-1/rules.d
new_socket=$(stage "$socket")
new_unit=$(stage "$unit")
new_rule=$(stage "$rule")

cat > "$new_socket" <<UNIT
[Unit]
Description=Private control socket directory for pangolin-cli.service
StopWhenUnneeded=yes

[Service]
Type=oneshot
RemainAfterExit=yes
# Do not take over the link while another tunnel is answering on it.
ExecStartPre=/bin/sh -c '! curl -sf --max-time 3 --unix-socket /run/olm.sock http://localhost/status >/dev/null'
# Only touch what is absent or our own: root's directory, and a link to exactly
# our socket. Anything else at those paths stops the service from starting.
ExecStartPre=/bin/sh -c '[ ! -e /run/pangolin-cli ] && [ ! -L /run/pangolin-cli ] || find /run/pangolin-cli -maxdepth 0 -type d -user 0 | grep -q .'
ExecStartPre=/bin/sh -c '[ ! -e /run/olm.sock ] && [ ! -L /run/olm.sock ] || readlink /run/olm.sock | grep -qx /run/pangolin-cli/olm.sock'
ExecStart=/usr/bin/install -d -m 0700 /run/pangolin-cli
ExecStart=/usr/bin/setfacl -m u:$uid:x /run/pangolin-cli
ExecStart=/usr/bin/ln -sfn /run/pangolin-cli/olm.sock /run/olm.sock
ExecStop=/bin/sh -c '! readlink /run/olm.sock | grep -qx /run/pangolin-cli/olm.sock || rm /run/olm.sock'
UNIT

cat > "$new_unit" <<UNIT
[Unit]
Description=Pangolin tunnel for $user (pangolin CLI)
Wants=network-online.target
Requires=pangolin-cli-socket.service
After=network-online.target pangolin-cli-socket.service

[Service]
Environment=SUDO_USER=$user SUDO_UID=$uid SUDO_GID=$gid
# The directory can be swapped for a link after setup, and systemd would follow
# it. So start only if what was made writable is that very directory.
ExecStart=/bin/sh -c 'readlink -e $config | grep -qxF $config && mountpoint -q $config && exec $bin up client --attach'
ProtectSystem=strict
ProtectHome=read-only
BindPaths=/run/pangolin-cli:/run
BindReadOnlyPaths=/run/dbus /run/systemd -/run/NetworkManager
ReadWritePaths=$config
# /proc/sys, /sys and devices other than the tunnel's stay out of reach, also
# through a link planted where the CLI writes its files.
ProtectKernelTunables=true
ProtectControlGroups=true
DevicePolicy=closed
DeviceAllow=/dev/net/tun rw
PrivateTmp=true
NoNewPrivileges=true
UNIT

cat > "$new_rule" <<RULE
polkit.addRule(function(action, subject) {
  if (action.id == "org.freedesktop.systemd1.manage-units" &&
      action.lookup("unit") == "pangolin-cli.service" &&
      ["start", "stop", "restart"].indexOf(action.lookup("verb")) >= 0 &&
      subject.user == "$user" && subject.local && subject.active) {
    return polkit.Result.YES;
  }
});
RULE
finish "$new_socket" '#'
finish "$new_unit" '#'
finish "$new_rule" '//'
# Only now that all three are complete. The unit requires the socket one.
mv -fT "$new_socket" "$socket"
mv -fT "$new_unit" "$unit"
mv -fT "$new_rule" "$rule"
systemctl daemon-reload
