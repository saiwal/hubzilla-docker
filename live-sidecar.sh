#!/bin/bash
# The spa-live sidecar (realtime chat/DMs/notifications, co-editing) of an
# Utsukta spa-core theme. Baked in as /usr/local/bin/hz-live and kept running
# by startup.sh as www-data. Idle until an admin turns it on in Admin → Live.
cd /var/www/html || exit 1
command -v bun >/dev/null || { echo "hz-live: no bun on this platform (arm/v7), live layer off" >&2; exit 0; }
# ponytail: first theme that ships it; every Utsukta theme deploys the same file.
server=$(ls extend/theme/*/*/spa-live/server.js 2>/dev/null | head -1)
[ -n "$server" ] || { echo "hz-live: no theme ships spa-live/server.js, live layer off" >&2; exit 0; }
secret=$(php -r 'require "include/cli_startup.php"; cli_startup();
  $s = \Zotlabs\Lib\Config::Get("spa", "live_secret");
  if (!$s) { $s = bin2hex(random_bytes(32)); \Zotlabs\Lib\Config::Set("spa", "live_secret", $s); }
  echo $s;' 2>/dev/null | tail -1)
[ -n "$secret" ] || { echo "hz-live: could not read the hub secret" >&2; exit 1; }
echo "hz-live: running $server"
# The hub over plain HTTP inside the container; Admin → Live's defaults (port
# 7789, wss://<hub>/live) match, so nothing else needs configuring.
LIVE_SECRET="$secret" HUB_URL=http://127.0.0.1 exec bun "$server"
