-- name: CreatePlaylist :one
INSERT INTO playlists (name, browse_id, thumbnail_url, created_at)
VALUES (?, ?, ?, ?)
RETURNING *;

-- name: GetPlaylist :one
SELECT * FROM playlists WHERE id = ?;

-- name: ListPlaylists :many
SELECT p.*, COUNT(ps.song_id) AS song_count
FROM playlists p
LEFT JOIN playlist_songs ps ON ps.playlist_id = p.id
GROUP BY p.id
ORDER BY p.created_at DESC;

-- name: RenamePlaylist :exec
UPDATE playlists SET name = ? WHERE id = ?;

-- name: DeletePlaylist :exec
DELETE FROM playlists WHERE id = ?;

-- name: ClearPlaylistSongs :exec
DELETE FROM playlist_songs WHERE playlist_id = ?;

-- name: AddSongToPlaylist :exec
INSERT INTO playlist_songs (playlist_id, song_id, position)
VALUES (
    sqlc.arg(playlist_id),
    sqlc.arg(song_id),
    COALESCE((SELECT MAX(ps2.position) + 1 FROM playlist_songs ps2 WHERE ps2.playlist_id = sqlc.arg(playlist_id)), 0)
)
ON CONFLICT(playlist_id, song_id) DO NOTHING;

-- name: RemoveSongFromPlaylist :exec
DELETE FROM playlist_songs WHERE playlist_id = ? AND song_id = ?;

-- name: ListPlaylistSongs :many
SELECT s.*, ps.position
FROM playlist_songs ps
JOIN songs s ON s.id = ps.song_id
WHERE ps.playlist_id = ?
ORDER BY ps.position ASC;

-- name: UpdatePlaylistSongPosition :exec
UPDATE playlist_songs SET position = ? WHERE playlist_id = ? AND song_id = ?;
