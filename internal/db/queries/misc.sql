-- name: ClearQueue :exec
DELETE FROM queue_items;

-- name: InsertQueueItem :exec
INSERT INTO queue_items (position, song_id, is_current, seek_ms)
VALUES (?, ?, ?, ?);

-- name: ListQueueItems :many
SELECT q.position, q.song_id, q.is_current, q.seek_ms,
       s.title, s.artists_text, s.duration_ms, s.thumbnail_url, s.explicit, s.is_local, s.local_path
FROM queue_items q
JOIN songs s ON s.id = q.song_id
ORDER BY q.position ASC;

-- name: UpsertLyrics :exec
INSERT INTO lyrics (song_id, plain, synced, start_offset_ms)
VALUES (?, ?, ?, ?)
ON CONFLICT(song_id) DO UPDATE SET
    plain = excluded.plain,
    synced = excluded.synced,
    start_offset_ms = excluded.start_offset_ms;

-- name: GetLyrics :one
SELECT * FROM lyrics WHERE song_id = ?;

-- name: InsertPlayEvent :exec
INSERT INTO play_events (song_id, played_at, play_time_ms)
VALUES (?, ?, ?);

-- name: ClearPlayEvents :exec
DELETE FROM play_events;

-- name: ListTopSongsSince :many
SELECT s.*, SUM(e.play_time_ms) AS period_play_time_ms
FROM play_events e
JOIN songs s ON s.id = e.song_id
WHERE e.played_at >= ?
GROUP BY e.song_id
ORDER BY period_play_time_ms DESC
LIMIT ?;

-- name: ListRecentUniqueSongs :many
SELECT s.*
FROM songs s
JOIN (
    SELECT song_id, MAX(played_at) AS last_played
    FROM play_events
    GROUP BY song_id
) r ON r.song_id = s.id
ORDER BY r.last_played DESC
LIMIT ?;

-- name: GetQuickPicksTrendingSeed :one
SELECT s.*
FROM play_events e
JOIN songs s ON s.id = e.song_id
WHERE s.is_local = 0
GROUP BY e.song_id
ORDER BY SUM(e.play_time_ms) DESC
LIMIT 1;

-- name: GetQuickPicksLastInteractionSeed :one
SELECT s.*
FROM play_events e
JOIN songs s ON s.id = e.song_id
WHERE s.is_local = 0
ORDER BY e.played_at DESC
LIMIT 1;

-- name: UpsertSearchHistory :exec
INSERT INTO search_history (query, searched_at)
VALUES (?, ?)
ON CONFLICT(query) DO UPDATE SET searched_at = excluded.searched_at;

-- name: ListSearchHistory :many
SELECT * FROM search_history ORDER BY searched_at DESC LIMIT ?;

-- name: DeleteSearchHistory :exec
DELETE FROM search_history WHERE query = ?;

-- name: ClearSearchHistory :exec
DELETE FROM search_history;
