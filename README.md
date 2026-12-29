# Pangolin Connect

![The panel connected and disconnected, with example data](preview.png)

A [Pangolin](https://pangolin.net) client for the Omarchy bar: connect and
disconnect, see your sites, and open or copy your public and private resources.
It drives the official [`pangolin` CLI](https://github.com/fosrl/cli), for
those who find the desktop app a poor fit for Hyprland.

This is an unofficial plugin, not affiliated with or endorsed by Fossorial.

## Requirements

- The official `pangolin` CLI, installed system-wide (`/usr/local/bin` or
  `/usr/bin`). Omarchy cannot install dependencies when a plugin is added, so
  if it is missing the panel offers to install it. `install-cli.sh` downloads
  release 0.24.3 from GitHub, checks it against the SHA-256 written in the
  script and copies it to `/usr/local/bin`. Newer releases reach the installer
  through plugin updates. The CLI may suggest `sudo pangolin update`; that
  installs a version not reviewed with this plugin. Installing the CLI yourself
  works too.

- `systemd-resolved` for the tunnel's DNS, plus `jq`, `curl` and `wl-copy`
  (all part of Omarchy)

## Install

```sh
omarchy plugin add https://github.com/Omar-sv88/omarchy-pangolin-connect.git --enable
pangolin login
```

If the Pangolin desktop app is installed, the CLI defaults to using its
session and cannot connect by itself. Give it its own, and stop the app's
service so two tunnels never compete:

```sh
pangolin companion disable
sudo systemctl disable --now pangolin-client
pangolin login
```

The first time you turn the switch on, a terminal asks for your password to
set up the service (see below). After that it connects without asking.

## Update

```sh
omarchy plugin update io.github.omar-sv88.pangolin
```

An update does not rewrite the system service. If you had set it up, run this to
get the current one; it applies from the next connection:

```sh
sudo sh ~/.config/omarchy/plugins/io.github.omar-sv88.pangolin/setup.sh
```

`setup.sh` changes nothing if one of its files was edited, or was written by
1.0.2 or earlier, which left no fingerprint. Check the file it names, move it out
of the way and run it again. To move all three from an earlier release:

```sh
for f in /etc/systemd/system/pangolin-cli.service \
         /etc/systemd/system/pangolin-cli-socket.service \
         /etc/polkit-1/rules.d/50-pangolin-cli.rules; do
  sudo mv "$f" "$f.bak"
done
```

## Remove

Removing the plugin does not remove the system service, so do that first:

```sh
sudo sh ~/.config/omarchy/plugins/io.github.omar-sv88.pangolin/setup.sh --remove
omarchy plugin remove io.github.omar-sv88.pangolin
```

The CLI stays installed. If the plugin installed it and nothing else uses it,
remove it with `sudo rm /usr/local/bin/pangolin`.

## Use

- **Left click** opens the panel. **Right click** connects or disconnects.
- Disconnected, the panel is just the switch. Connected, it lists sites (tunnel
  address, direct or relay, latency), private resources and public ones.
- Clicking a web resource opens it in the browser; anything else is copied.
  Clicking a site copies its tunnel address.
- Organization and exit node are changed from the foot of the panel.
- Keys: arrows or `j`/`k`, `Enter`, `t` connects or disconnects, `r` refreshes.

English and Spanish are included.

## Security

Read this before installing.

**Passwordless connect.** `setup.sh` installs three files as root:

- `/etc/systemd/system/pangolin-cli.service`, which runs
  `pangolin up client --attach` as root. It cannot write to the filesystem
  apart from `~/.config/pangolin`, its own `/run` and `/tmp`, and device files;
  `/proc/sys` and `/sys` are read-only and `/dev/net/tun` is the only hardware
  device it can open. So subnet router mode does not work under this service
- `/etc/systemd/system/pangolin-cli-socket.service`, which runs with it and
  prepares the private directory for the control socket
- `/etc/polkit-1/rules.d/50-pangolin-cli.rules`, which lets your user (in an
  active local session) start, stop and restart that one unit

The trade-off: **any program running as your user** can then bring the VPN up
or down without asking. It can also edit `~/.config/pangolin`, which the
service reads, and so point the tunnel (routes and DNS included) at another
server. If that is not acceptable, do not run `setup.sh`; connect with
`pangolin up` instead, and the panel still shows status and disconnects.

**Control socket.** The CLI creates its control socket world-writable and
without authentication, so any local account could stop the tunnel. The service
keeps it in `/run/pangolin-cli`, which only root and your user can enter, with
`/run/olm.sock` linking to it. A tunnel started by hand with `pangolin up` does
not get this protection.

The service keeps root's usual capabilities: these limits are about what it can
write, not a full sandbox. `setup.sh` itself is run with `sudo` from the plugin
directory, which your user can modify, so read it before running it.

`setup.sh` ends each file it writes with a fingerprint of its content, and only
replaces or removes a file that still matches it. Each file is put in place
complete, so if setup or removal is interrupted, run it again. It gives the
service a CLI that only root can modify. The service does not start if something
else is at `/run/olm.sock`, such as a socket left behind by a `pangolin up` that
was killed; remove it, or reboot.

**Session token.** The CLI cannot list all resources or site addresses, so
`resources.sh` reads your session token from
`~/.config/pangolin/accounts.json` and calls your Pangolin server's API over
HTTPS. The token is passed to `curl` on stdin, never as an argument, and is not
printed or stored elsewhere. It runs when you open the panel.

## How it works

- `Panel.qml`: the bar icon and the panel
- `Model.js`: parsing and validation, no QML dependencies
- `account.sh`: which account is active, without its secrets
- `install-cli.sh`: the pinned official CLI
- `resources.sh`: resources and sites from the server API
- `setup.sh`: the passwordless service
- Status and disconnect use the tunnel's local socket (`/var/run/olm.sock`)

The server API used here is the one Pangolin's web interface uses, not a stable
public one, so a server update can break the resource list. Listing site
addresses needs permission to list sites; without it they are left out.

## Development

```sh
node --test tests/
omarchy plugin validate .
```

## License

MIT, see [LICENSE](LICENSE), **except `pangolin.png`**: the Pangolin logo is a
trademark of Fossorial, Inc., derived from the icon of its
[client](https://github.com/fosrl/windows-linux) (AGPL-3), and is included only
to identify the service.
