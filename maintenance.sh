#!/bin/bash
# Daily housekeeping that Hubzilla doesn't do itself (run from /etc/crontab).
#  - Rotates Hubzilla's log file (system.logfile), which otherwise grows forever.
#  - Sundays: runs Hubzilla's own cleanup scripts (util/cleanup_*) and prunes
#    unused cached avatars (hz-prune-avatars), then gives
#    the space freed by them and by Hubzilla's expiry back to the disk (InnoDB
#    never shrinks a table on its own) and page-compresses the big tables.

# Cron doesn't see the container env; startup.sh writes the DB credentials here.
. /etc/hubzilla-db.env || exit 1
export MYSQL_PWD="$DB_PASS"
sql() { mariadb --no-defaults -h "$DB_HOST" -u "$DB_USER" -N -B "$DB_NAME" -e "$1"; }

LOG_MAX_MB="${LOG_MAX_MB:-50}"
TABLES="item cache iconfig term xconfig xchan abconfig dreport notify session"

# Log rotation: keep the current file and one older one, each at most LOG_MAX_MB.
logfile=$(sql "SELECT v FROM config WHERE cat='system' AND k='logfile'")
if [ -n "$logfile" ]; then
    case "$logfile" in /*) ;; *) logfile="/var/www/html/$logfile" ;; esac
    if [ -f "$logfile" ] && [ "$(stat -c %s "$logfile")" -gt $((LOG_MAX_MB * 1048576)) ]; then
        mv -f "$logfile" "$logfile.1"   # Hubzilla recreates it on the next write
    fi
fi

[ "$(date +%u)" = 7 ] || exit 0

# Remote accounts/sites dead for over a year and referenced by nothing (no
# connection, post, photo or event). 100 per script per run; a backlog drains weekly.
su www-data -s /bin/bash -c "cd /var/www/html && util/cleanup_deleted_hublocs delete; util/cleanup_dead_sites delete"

# Cached avatars of remote accounts nothing refers to any more (see prune-avatars.php).
su www-data -s /bin/bash -c "cd /var/www/html && hz-prune-avatars"

for t in $TABLES; do
    opts=$(sql "SELECT LOWER(create_options) FROM information_schema.tables WHERE table_schema=DATABASE() AND table_name='$t'")
    case "$opts" in
        *page_compressed*) sql "OPTIMIZE TABLE \`$t\`" >/dev/null ;;
        # First run per table: rebuilding it compressed also reclaims its free space.
        *) sql "ALTER TABLE \`$t\` PAGE_COMPRESSED=1" ;;
    esac
done
