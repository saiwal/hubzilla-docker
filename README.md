# Hubzilla-docker

> **Upgrading from an older checkout?** `.env` and `docker-compose.yml` are now gitignored; the repo ships `.env.example` and `docker-compose.yml.example` instead. A plain `git pull` will fail (or delete your `docker-compose.yml`), so keep your copies aside while pulling:
>
> ```
> cp .env .env.bak; cp docker-compose.yml docker-compose.yml.bak
> git checkout -- .env docker-compose.yml
> git pull
> mv .env.bak .env; mv docker-compose.yml.bak docker-compose.yml
> ```
>
> Existing `.env` files keep working: the new `HZ_REPO`, `ADDON_REPOS` and `THEME_REPOS` settings default to the previous built-in repos. See `.env.example` to customise them.

## Features:

- Use Docker Compose to set up a fully functional [Hubzilla](https://hubzilla.org/page/info/discover) instance with just a few commands.
- Multi-arch prebuilt images available for amd64 and arm64. There is no 32-bit image (arm/v7, i386): Hubzilla's dependencies need a 64-bit PHP and refuse every request on a 32-bit one. On a Raspberry Pi 3 or newer, install a 64-bit OS and use the arm64 image.
- Continuous Updates: The Docker image is built to allow for easy updates whenever new changes are made to the Hubzilla core or its dependencies or optionally can be pinned to specific version.
- SMTP Integration: Built-in support for sending emails using [ssmtp](https://wiki.archlinux.org/title/SSMTP), making it easy to configure email notifications for your Hubzilla instance.
- Ships with the [Utsukta hub themes](https://github.com/saiwal/Utsukta-hub-themes) repo (including `solidified`, the SPA theme), auto updates on first start and subsequent container restarts.
- Realtime ready: the SPA theme's optional live sidecar (instant chat, DMs and notifications, live co-editing) runs inside the container; turn it on in Admin → Live.

## Getting started

To get started with the project, simply follow these steps below.

### Deploying with prebuilt image

- Clone the Repository:

```
git clone https://github.com/saiwal/hubzilla-docker.git
cd hubzilla-docker
```

- Configure Your Environment: Copy the example files, then update `.env` with your SMTP and database details (both copies are gitignored):

```
cp .env.example .env
cp docker-compose.yml.example docker-compose.yml
```

- Run the Container:

```
docker compose up -d
```

### building image

Replace the following

```
image: ghcr.io/saiwal/hubzilla-docker:latest
```

with:

```
    build:
      context: .
      dockerfile: Dockerfile
      args:  # Pass build arguments here
        SSMTP_ROOT: ${SSMTP_ROOT}
        SSMTP_MAILHUB: ${SSMTP_MAILHUB}
        SSMTP_AUTHUSER: ${SSMTP_AUTHUSER}
        SSMTP_AUTHPASS: ${SSMTP_AUTHPASS}
        SSMTP_USESTARTTLS: ${SSMTP_USESTARTTLS}
        SSMTP_FROMLINEOVERRIDE: ${SSMTP_FROMLINEOVERRIDE}
        REVALIASES_ROOT: ${REVALIASES_ROOT}
        REVALIASES_WWWDATA: ${REVALIASES_WWWDATA}
      image: hubzilla

```

- Build and Run the Container:

```
docker compose up -d
```

or the following if you need a clean rebuild:

```
docker build --no-cache -t hubzilla -f Dockerfile .
docker compose up -d
```

Access Your Hubzilla Instance: Navigate to https://domain.tld (or the appropriate URL) to view your Hubzilla instance.

## Updating

Simply restart the container and it will pull the latest version of hubzilla from its repository and update addon/theme repositories.

```
docker compose restart
```

## Pinning/switching Hubzilla version

By default (`HUBZILLA_VERSION=master` in `.env`) the container tracks the `master` branch and updates on every restart. Set `HUBZILLA_VERSION` to a branch (e.g. `dev`) to track a different branch instead, or to a release tag (e.g. `9.4.4`) to pin to that exact version — pinned checkouts stop auto-updating on restart. Change the value in `.env` and restart:

```
docker compose restart
```

Prebuilt images are also tagged with the Hubzilla version current at build time (e.g. `ghcr.io/saiwal/hubzilla-docker:9.4.4`, overwritten by later rebuilds) and with that version plus the image's PHP version (e.g. `:9.4.4-php8.5`) in addition to `:latest`, for traceability — note this only reflects what version was current when the image was built, it does not pin the container's Hubzilla checkout (use `HUBZILLA_VERSION` for that).

## Custom core/addon/theme repos

Set these in `.env` and restart:

- `HZ_REPO` — Hubzilla core repo (default `https://framagit.org/hubzilla/core.git`).
- `ADDON_REPOS` / `THEME_REPOS` — comma-separated `<url> <name> [tag]` entries, e.g.
  `ADDON_REPOS=https://framagit.org/hubzilla/addons.git addons-official 9.4.4, https://example.com/more.git more-addons`

New repos are added on the next restart and unpinned repos are updated on every restart. The optional tag pins a repo to that release tag; drop it to return the repo to its default branch. Removing an entry does not delete an already-added repo.

## Advanced hub configuration

To edit `.htconfig.php` for configuring advanced hubzilla features connect to container using:

```
docker exec -it <hubzilla_container_name> bash
```

and use `nano` or `vim` to edit `.htconfig.php`

You may refer to the [official mariadb instructions](https://mariadb.com/docs/server/server-management/install-and-upgrade-mariadb/installing-mariadb/binary-packages/automated-mariadb-deployment-and-administration/docker-and-mariadb/installing-and-using-mariadb-via-docker) for accessing, configuring and optimizing your database.

## Keeping the database small

Hubzilla expires imported posts on its own, but the files on disk never shrink
and a few defaults keep more than needed. This image adds `hz-maintenance`
(`maintenance.sh`, daily at 04:30 UTC, output in `docker logs`):

- rotates Hubzilla's log file (Admin → Logs) once it passes 50 MB, keeping one old copy
- on Sundays, runs Hubzilla's `util/cleanup_deleted_hublocs` and
  `util/cleanup_dead_sites`, which remove remote channels and sites that have
  been gone for over a year and aren't referenced by any connection, post,
  photo or event (100 of each per week)
- on Sundays, runs `hz-prune-avatars`: Hubzilla caches the avatar of every remote
  account it ever sees and keeps it forever. This removes the avatars of accounts
  nothing on the hub refers to any more, plus avatar files with no database row.
  Such an account shows the default avatar until it turns up again, when its own is
  fetched afresh. On one hub this was 4.8 of 5.6 GB in `store/[data]/[xchan]`.
  Preview with `docker exec -u www-data -w /var/www/html hubzilla_app hz-prune-avatars dry`.
- on Sundays, rebuilds the big tables page-compressed (first run) or optimizes
  them (later runs), which gives the space freed by expiry back to the disk.
  Hubzilla's text compresses about 5×. The first run rebuilds `item` once,
  which takes a while on a large hub.

`db/hubzilla.cnf` turns compression on for new tables. Existing deployments:
add the `db/hubzilla.cnf` mount and the `logging:` blocks from
`docker-compose.yml.example` to your `docker-compose.yml`, then `docker compose up -d`.

Recommended settings, applied once (run in the app container):

```
docker exec -u www-data -w /var/www/html hubzilla_app util/config system cache_expire_days 1
docker exec -u www-data -w /var/www/html hubzilla_app util/config system expire_delivery_reports 3
docker exec -u www-data -w /var/www/html hubzilla_app util/config system sys_expire_days 7
docker exec -u www-data -w /var/www/html hubzilla_app util/config system jpeg_quality 85
```

- `cache_expire_days` (default 7): fetched remote objects are only reused for
  10 minutes, so a week of them is dead weight. Everything in `cache` is refetched on demand.
- `expire_delivery_reports` (default 10): days of per-post delivery reports.
- `jpeg_quality` (default 100): Hubzilla re-encodes every stored JPEG (thumbnails,
  cached avatars) at full quality. 85 looks the same at 2-3x smaller. New images only.
- `sys_expire_days` (default 30): days the public stream keeps posts. If you
  don't use the public stream, `util/config system disable_discover_tab 1`
  also stops importing posts for it.
- `default_expire_days` (default 30, Admin → Site): days other people's posts
  stay in your stream. Your own and starred posts are never expired.
- Keep Hubzilla's log off, or at a low level, in production (Admin → Logs).
- Hubs from before Hubzilla 7 may still keep photo thumbnails in the database.
  Check with `util/storageconv stats` and move them to disk once with `util/storageconv fs`.

To see where space goes:

```
docker exec hubzilla_db mariadb -u root -p"$ROOT_PASSWORD" "$DB_NAME" -e "SELECT table_name, ROUND((data_length+index_length)/1048576) mb, ROUND(data_free/1048576) free_mb FROM information_schema.tables WHERE table_schema=DATABASE() ORDER BY 2 DESC LIMIT 15"
```

## Why Docker?

Using Docker for Hubzilla provides several advantages:

- Isolation: Each instance runs in its own container, preventing conflicts with other applications.
- Portability: Easily move your setup between different environments (development, staging, production) with minimal effort.
- Consistency: The same environment can be replicated on any machine that supports Docker, ensuring that "it works on my machine" is no longer a valid excuse.

## Tips

- Using `http://` instead of `https://` in siteurl on initial setup will break federation and discovery. Make sure to use SSL and https.
- SMTP environment variables are necessary for admin registration. Make sure they are specified in the `.env` files correctly. Use app passwords if necessary for services with TFA(gmail, etc.).
- Upload size limit is controlled by custom-php.ini, currently set to 20MB. Change if needed to appropriate value.

## Live layer (realtime)

The `solidified` theme family has an optional realtime helper, the *live sidecar*. The image ships [Bun](https://bun.sh) and starts the sidecar with the container (`hz-live`, as www-data; it restarts it if it dies), and Apache passes `/live` to it as a websocket. Nothing else to configure: the secret is created on first start and Admin → Live's defaults match.

1. Make sure your front reverse proxy forwards websockets on `/live` (nginx: `proxy_http_version 1.1` plus the `Upgrade`/`Connection` headers; nginx-proxy does this by default, Nginx Proxy Manager has a "Websockets support" switch).
2. In the hub, Admin → Live → **Use the live sidecar**. The status card shows it running within 30 seconds.

Until it's switched on the hub works exactly as before. If the theme doesn't ship `spa-live/server.js` yet, the log says so and the container looks again every 5 minutes, so updating the theme is enough.

Admin → Live says it isn't running? `docker compose logs app | grep hz-live` shows what the launcher found; `docker exec hubzilla_app curl -s http://127.0.0.1:7789/health` should answer `{"v":1,…}`.

## Adjusting for use behind a reverse proxy

If you are exposing the containers to the public behind a reverse proxy, some additional steps are needed for logging in the IP addresses of visitors:

1. Access the console of your app container by `docker exec -it <container name> bash`.
2. Enable the `mod_remoteip` module in apache `a2enmod remoteip`.
3. Update the apache configuration, add the following to `/etc/apache2/sites-enabled/default000.conf` and replace the IP with the IP of the reverse proxy.

```
    <IfModule mod_remoteip.c>
        RemoteIPHeader X-Forwarded-For
        # Specify the trusted proxy IPs (replace with your Reverse Proxy IP or network)
        RemoteIPTrustedProxy <REVERSE_PROXY_IP>
    </IfModule>
```

4. Restart apache with `systemctl restart apache2`.
5. Check the logs with `docker compose logs --follow --tail=50`.

## Contributions and Feedback:

I welcome any contributions, suggestions, or feedback you might have! If you find any issues or have ideas for new features, please don’t hesitate to reach out or open an issue on the GitHub repository.
