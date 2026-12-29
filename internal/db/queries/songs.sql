-- name: UpsertSong :exec
INSERT INTO songs (
    id, title, artists_text, duration_ms, thumbnail_url,
    explicit, is_local, local_path, created_at
) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
ON CONFLICT(id) DO UPDATE SET
    title = excluded.title,
    artists_text = excluded.artists_text,
    duration_ms = CASE WHEN excluded.duration_ms > 0 THEN excluded.duration_ms ELSE songs.duration_ms END,
    thumbnail_url = CASE WHEN excluded.thumbnail_url != '' THEN excluded.thumbnail_url ELSE songs.thumbnail_url END,
    explicit = excluded.explicit,
    local_path = CASE WHEN excluded.local_path != '' THEN excluded.local_path ELSE songs.local_path END;

-- name: GetSong :one
SELECT * FROM songs WHERE id = ?;

-- name: DeleteSong :exec
DELETE FROM songs WHERE id = ?;

-- name: DeleteLocalSongByPath :exec
DELETE FROM songs WHERE is_local = 1 AND local_path = ?;

-- name: ListRemoteSongsByDateDesc :many
SELECT * FROM songs WHERE is_local = 0 ORDER BY created_at DESC;

-- name: ListRemoteSongsByTitleAsc :many
SELECT * FROM songs WHERE is_local = 0 ORDER BY title COLLATE NOCASE ASC;

-- name: ListRemoteSongsByPlayTimeDesc :many
SELECT * FROM songs WHERE is_local = 0 ORDER BY total_play_time_ms DESC;

-- name: ListLocalSongs :many
SELECT * FROM songs WHERE is_local = 1 ORDER BY title COLLATE NOCASE ASC;

-- name: ListFavorites :many
SELECT * FROM songs WHERE liked_at IS NOT NULL ORDER BY liked_at DESC;

-- name: SetSongLikedAt :exec
UPDATE songs SET liked_at = ? WHERE id = ?;

-- name: IncrementSongPlayTime :exec
UPDATE songs SET total_play_time_ms = total_play_time_ms + ? WHERE id = ?;

-- name: SetSongBlacklisted :exec
UPDATE songs SET blacklisted = ? WHERE id = ?;

-- name: ListBlacklistedSongIDs :many
SELECT id FROM songs WHERE blacklisted = 1;

-- name: UpsertAudioFormat :exec
INSERT INTO audio_formats (song_id, itag, mime_type, bitrate, content_length, last_modified, loudness_db)
VALUES (?, ?, ?, ?, ?, ?, ?)
ON CONFLICT(song_id) DO UPDATE SET
    itag = excluded.itag,
    mime_type = excluded.mime_type,
    bitrate = excluded.bitrate,
    content_length = excluded.content_length,
    last_modified = excluded.last_modified,
    loudness_db = excluded.loudness_db;

-- name: GetAudioFormat :one
SELECT * FROM audio_formats WHERE song_id = ?;

-- name: SearchSongsLike :many
SELECT *
FROM songs
WHERE title LIKE '%' || sqlc.arg(query) || '%'
   OR artists_text LIKE '%' || sqlc.arg(query) || '%'
ORDER BY title COLLATE NOCASE ASC
LIMIT sqlc.arg(limit);
