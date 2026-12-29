#!/bin/sh
# Prints "missing", or: "service" if the passwordless service is installed,
# then "ok", then the active account's non-secret fields if signed in.
# accounts.json also holds session tokens, so only those fields are picked.
command -v pangolin >/dev/null || { echo missing; exit; }
# The override is for the tests.
[ -f "${PANGOLIN_UNIT:-/etc/systemd/system/pangolin-cli.service}" ] && echo service
# Only a plain file of a sane size is read: not a link, pipe or device.
file="$HOME/.config/pangolin/accounts.json"
[ -f "$file" ] && [ ! -L "$file" ] && [ "$(stat -c %s "$file")" -le 1048576 ] || { echo ok; exit; }
# The CLI lowercases the top-level and account keys ("activeuserid"), not the values.
jq -r '(with_entries(.key |= ascii_downcase).activeuserid // "" | ascii_downcase) as $u
  | first(.accounts // {} | to_entries[] | select((.key | ascii_downcase) == $u) | .value) // null
  | if . == null then "ok" else "ok", ({email, orgId} | map_values(tostring | .[0:200]) | tojson) end' "$file" 2>/dev/null || echo ok
