#!/bin/sh
# Run once as root: lets one user start and stop the Pangolin tunnel without a
# password, and nothing else. `setup.sh --remove` undoes it.
set -eu
unit=/etc/systemd/system/pangolin-cli.service
socket=/etc/systemd/system/pangolin-cli-socket.service
rule=/etc/polkit-1/rules.d/50-pangolin-cli.rules

[ "$(id -u)" = 0 ] || { echo "Run with sudo." >&2; exit 1; }

if [ "${1:-}" = --remove ]; then
  systemctl stop pangolin-cli.service 2>/dev/null || true
  rm -f "$unit" "$socket" "$rule"
  systemctl daemon-reload
  exit
fi

# The service runs this as root, so it must be one only root can replace.
bin=
for path in /usr/local/bin/pangolin /usr/bin/pangolin; do
  if [ -x "$path" ] && [ "$(stat -Lc %u "$path")" = 0 ]; then bin=$path; break; fi
done
[ -n "$bin" ] || { echo "Install the pangolin CLI system-wide first (/usr/local/bin)." >&2; exit 1; }

uid=${SUDO_UID:-${PKEXEC_UID:?run through sudo or pkexec}}
user=$(id -nu "$uid")
gid=$(id -g "$uid")
home=$(getent passwd "$uid" | cut -d: -f6)
printf '%s' "$user" | grep -Eqx '[a-z_][a-z0-9_-]*' || { echo "Unsupported user name." >&2; exit 1; }
printf '%s' "$home" | grep -Eqx '/[A-Za-z0-9._/-]+' || { echo "Unsupported home path." >&2; exit 1; }

[ -d "$home/.config/pangolin" ] || { echo "Run 'pangolin login' first." >&2; exit 1; }

# The CLI reads the account of SUDO_USER. It runs as root over files that user
# can write, so the filesystem is read-only apart from those and its own /run:
# a planted symlink cannot make it overwrite anything else.
#
# The CLI creates its control socket world-writable and unauthenticated. So the
# service gets a private /run, a directory only root and this user can enter,
# and /run/olm.sock is just a link into it. D-Bus, systemd-resolved and
# NetworkManager are bound back in for DNS. The directory and the link are made
# by a second unit, as the tunnel's own commands only see the private /run.
cat > "$socket" <<UNIT
[Unit]
Description=Private control socket directory for pangolin-cli.service
StopWhenUnneeded=yes

[Service]
Type=oneshot
RemainAfterExit=yes
# Do not take over the link while another tunnel is answering on it.
ExecStartPre=/bin/sh -c '! curl -sf --max-time 3 --unix-socket /run/olm.sock http://localhost/status >/dev/null'
ExecStart=/usr/bin/install -d -m 0700 /run/pangolin-cli
ExecStart=/usr/bin/setfacl -m u:$uid:x /run/pangolin-cli
ExecStart=/usr/bin/ln -sfn /run/pangolin-cli/olm.sock /run/olm.sock
ExecStop=/bin/sh -c '[ ! -L /run/olm.sock ] || rm /run/olm.sock'
UNIT

cat > "$unit" <<UNIT
[Unit]
Description=Pangolin tunnel for $user (pangolin CLI)
Wants=network-online.target
Requires=pangolin-cli-socket.service
After=network-online.target pangolin-cli-socket.service

[Service]
Environment=SUDO_USER=$user SUDO_UID=$uid SUDO_GID=$gid
ExecStart=$bin up client --attach
ProtectSystem=strict
ProtectHome=read-only
BindPaths=/run/pangolin-cli:/run
BindReadOnlyPaths=/run/dbus /run/systemd -/run/NetworkManager
ReadWritePaths=$home/.config/pangolin
PrivateTmp=true
NoNewPrivileges=true
UNIT

install -d /etc/polkit-1/rules.d
cat > "$rule" <<RULE
polkit.addRule(function(action, subject) {
  if (action.id == "org.freedesktop.systemd1.manage-units" &&
      action.lookup("unit") == "pangolin-cli.service" &&
      ["start", "stop", "restart"].indexOf(action.lookup("verb")) >= 0 &&
      subject.user == "$user" && subject.local && subject.active) {
    return polkit.Result.YES;
  }
});
RULE
chmod 644 "$unit" "$socket" "$rule"
systemctl daemon-reload
