#!/bin/sh
# Prints the resources the active account can reach, public and private, as
# the web launcher lists them. The CLI only offers aliases, so this asks the
# Pangolin server directly. The session token goes to that server over HTTPS
# only, through curl's stdin (never argv), and is never printed.
file="$HOME/.config/pangolin/accounts.json"
# Only a plain file of a sane size is read: not a link, pipe or device.
[ -f "$file" ] && [ ! -L "$file" ] && [ "$(stat -c %s "$file")" -le 1048576 ] || { echo "error account"; exit; }
field() {
  jq -r --arg f "$1" '(with_entries(.key |= ascii_downcase).activeuserid // "" | ascii_downcase) as $u
    | first(.accounts // {} | to_entries[] | select((.key | ascii_downcase) == $u) | .value[$f]) // ""' "$file" 2>/dev/null
}

host=$(field host); host=${host%/}; host=${host%/api/v1}
case $host in
  https://*) ;;
  *://*) echo "error insecure"; exit ;;
  *) host="https://$host" ;;
esac
org=$(field orgId)
token=$(field sessionToken)

# Refuse anything that could change the URL or the curl config. grep checks line
# by line, so a line break has to be refused first.
case "$host$org$token" in
  *'
'*) echo "error account"; exit ;;
esac
printf '%s' "$host" | grep -Eqx 'https://[A-Za-z0-9.-]+(:[0-9]+)?' || { echo "error account"; exit; }
printf '%s' "$org" | grep -Eqx '[A-Za-z0-9._-]+' || { echo "error account"; exit; }
printf '%s' "$token" | grep -Eqx '[A-Za-z0-9._=-]+' || { echo "error account"; exit; }

# Prints the response body, or "error <reason>" and fails.
get() {
  body=$(printf 'header = "Cookie: p_session_token=%s"\n' "$token" |
    curl -q -sS -K - --proto '=https' --max-time 15 --max-filesize 4194304 \
      -H 'X-CSRF-Token: x-csrf-protection' -w '\n%{http_code}' \
      "$host/api/v1/org/$org/$1" 2>/dev/null) || { echo "error network"; return 1; }
  code=$(printf '%s' "$body" | tail -n 1)
  [ "$code" = 200 ] || { echo "error $code"; return 1; }
  printf '%s' "$body" | sed '$d'
}

resources=$(get 'launcher/resources?groupKey=__all__&page=1&pageSize=500') || { echo "$resources"; exit; }
echo ok
# Both lists are cut to a number of entries and a length per field.
printf '%s' "$resources" | jq -c '[limit(500; .data.resources[]) | {resourceType, name, mode, enabled,
  accessCopyValue, accessUrl} | map_values(if type == "string" then .[0:300] elif type == "boolean" then . else null end)]'
# The sites' tunnel addresses; an empty list if this user may not read them.
sites=$(get 'sites?page=1&pageSize=200') && printf '%s' "$sites" | jq -c '[limit(200; .data.sites[]) |
  {siteId: (.siteId | numbers), address: (.address | tostring | .[0:64])}]' || echo '[]'
