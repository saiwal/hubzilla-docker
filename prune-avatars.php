#!/usr/bin/env php
<?php
/*
 * Weekly, from hz-maintenance (as www-data, in the web root). Hubzilla caches the
 * avatar of every remote account it ever sees in store/[data]/[xchan] and only
 * deletes it with the account. This removes:
 *  - avatars of accounts nothing on the hub refers to any more (no connection,
 *    no post, not a local channel, not in the directory);
 *  - avatar files no photo row points at.
 * A pruned account shows the default avatar until it is seen again: ActivityPub
 * re-imports the avatar on every actor update, and the reset xchan_photo_date
 * makes Zot's "photo updated" check pass.
 *
 * Usage: hz-prune-avatars [dry]
 */

if (!file_exists('include/cli_startup.php')) {
	echo 'Run from the Hubzilla web root' . PHP_EOL;
	exit(1);
}
require_once('include/cli_startup.php');
cli_startup();

$dry = ($argv[1] ?? '') === 'dry';
$xchanDir = 'store/[data]/[xchan]';

// 1. Unreferenced accounts. Photos refreshed in the last week are left alone so an
// account whose first post is still arriving keeps its avatar.
$pruned = 0;
$lastHash = '';
do {
	$rows = q("SELECT DISTINCT p.xchan, p.resource_id FROM photo p
		WHERE p.photo_usage = %d AND p.uid = 0 AND p.xchan > '%s'
		AND p.edited < %s - INTERVAL %s
		AND NOT EXISTS (SELECT 1 FROM abook a WHERE a.abook_xchan = p.xchan)
		AND NOT EXISTS (SELECT 1 FROM item i WHERE i.author_xchan = p.xchan)
		AND NOT EXISTS (SELECT 1 FROM item i WHERE i.owner_xchan = p.xchan)
		AND NOT EXISTS (SELECT 1 FROM channel c WHERE c.channel_hash = p.xchan)
		AND NOT EXISTS (SELECT 1 FROM xprof x WHERE x.xprof_hash = p.xchan)
		ORDER BY p.xchan LIMIT 500",
		intval(PHOTO_XCHAN),
		dbesc($lastHash),
		db_utcnow(),
		db_quoteinterval('7 DAY')
	);
	foreach ($rows ?: [] as $r) {
		$lastHash = $r['xchan'];
		$pruned++;
		if ($dry) {
			continue;
		}
		attach_drop_photo(0, $r['resource_id']);
		q("UPDATE xchan SET xchan_photo_l = '%s', xchan_photo_m = '%s', xchan_photo_s = '%s',
			xchan_photo_mimetype = 'image/png', xchan_photo_date = '%s' WHERE xchan_hash = '%s'",
			dbesc(z_root() . '/' . get_default_profile_photo()),
			dbesc(z_root() . '/' . get_default_profile_photo(80)),
			dbesc(z_root() . '/' . get_default_profile_photo(48)),
			dbesc(NULL_DATE),
			dbesc($r['xchan'])
		);
	}
} while ($rows);

// 2. Files without a photo row. Thumbnails are written before their row, so skip
// anything modified in the last day.
$known = [];
foreach (q("SELECT content FROM photo WHERE os_storage = 1 AND content LIKE '%s'", dbesc($xchanDir . '/%')) ?: [] as $r) {
	$known[dbunescbin($r['content'])] = true;
}
$orphans = 0;
$bytes = 0;
$cutoff = time() - 86400;
if (is_dir($xchanDir)) {
	foreach (new RecursiveIteratorIterator(new RecursiveDirectoryIterator($xchanDir, FilesystemIterator::SKIP_DOTS)) as $f) {
		if (isset($known[$f->getPathname()]) || $f->getMTime() > $cutoff) {
			continue;
		}
		$orphans++;
		$bytes += $f->getSize();
		if (!$dry) {
			@unlink($f->getPathname());
		}
	}
}

echo ($dry ? '[dry run] ' : '') . "avatars pruned: $pruned accounts; orphan files removed: $orphans ("
	. round($bytes / 1048576, 1) . ' MB)' . PHP_EOL;
