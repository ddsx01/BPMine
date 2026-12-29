-- name: UpsertArtist :exec
INSERT INTO artists (id, name, thumbnail_url, bookmarked_at, updated_at)
VALUES (?, ?, ?, ?, ?)
ON CONFLICT(id) DO UPDATE SET
    name = excluded.name,
    thumbnail_url = CASE WHEN excluded.thumbnail_url != '' THEN excluded.thumbnail_url ELSE artists.thumbnail_url END,
    updated_at = excluded.updated_at;

-- name: GetArtist :one
SELECT * FROM artists WHERE id = ?;

-- name: SetArtistBookmarkedAt :exec
UPDATE artists SET bookmarked_at = ? WHERE id = ?;

-- name: ListBookmarkedArtists :many
SELECT * FROM artists WHERE bookmarked_at IS NOT NULL ORDER BY name COLLATE NOCASE ASC;

-- name: UpsertAlbum :exec
INSERT INTO albums (id, title, description, thumbnail_url, year, authors_text, share_url, other_info, bookmarked_at, updated_at)
VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
ON CONFLICT(id) DO UPDATE SET
    title = excluded.title,
    description = CASE WHEN excluded.description != '' THEN excluded.description ELSE albums.description END,
    thumbnail_url = CASE WHEN excluded.thumbnail_url != '' THEN excluded.thumbnail_url ELSE albums.thumbnail_url END,
    year = CASE WHEN excluded.year != '' THEN excluded.year ELSE albums.year END,
    authors_text = CASE WHEN excluded.authors_text != '' THEN excluded.authors_text ELSE albums.authors_text END,
    share_url = CASE WHEN excluded.share_url != '' THEN excluded.share_url ELSE albums.share_url END,
    other_info = CASE WHEN excluded.other_info != '' THEN excluded.other_info ELSE albums.other_info END,
    updated_at = excluded.updated_at;

-- name: GetAlbum :one
SELECT * FROM albums WHERE id = ?;

-- name: SetAlbumBookmarkedAt :exec
UPDATE albums SET bookmarked_at = ? WHERE id = ?;

-- name: ListBookmarkedAlbums :many
SELECT * FROM albums WHERE bookmarked_at IS NOT NULL ORDER BY title COLLATE NOCASE ASC;

-- name: LinkSongArtist :exec
INSERT INTO song_artists (song_id, artist_id) VALUES (?, ?) ON CONFLICT DO NOTHING;

-- name: LinkSongAlbum :exec
INSERT INTO song_albums (song_id, album_id, position) VALUES (?, ?, ?) ON CONFLICT DO NOTHING;
