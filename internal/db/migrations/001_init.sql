CREATE TABLE IF NOT EXISTS songs (
    id TEXT PRIMARY KEY,
    title TEXT NOT NULL,
    artists_text TEXT NOT NULL DEFAULT '',
    duration_ms INTEGER NOT NULL DEFAULT 0,
    thumbnail_url TEXT NOT NULL DEFAULT '',
    liked_at INTEGER,
    total_play_time_ms INTEGER NOT NULL DEFAULT 0,
    loudness_boost REAL NOT NULL DEFAULT 0,
    blacklisted INTEGER NOT NULL DEFAULT 0,
    explicit INTEGER NOT NULL DEFAULT 0,
    is_local INTEGER NOT NULL DEFAULT 0,
    local_path TEXT NOT NULL DEFAULT '',
    created_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS artists (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    thumbnail_url TEXT NOT NULL DEFAULT '',
    bookmarked_at INTEGER,
    updated_at INTEGER
);

CREATE TABLE IF NOT EXISTS albums (
    id TEXT PRIMARY KEY,
    title TEXT NOT NULL,
    description TEXT NOT NULL DEFAULT '',
    thumbnail_url TEXT NOT NULL DEFAULT '',
    year TEXT NOT NULL DEFAULT '',
    authors_text TEXT NOT NULL DEFAULT '',
    share_url TEXT NOT NULL DEFAULT '',
    other_info TEXT NOT NULL DEFAULT '',
    bookmarked_at INTEGER,
    updated_at INTEGER
);

CREATE TABLE IF NOT EXISTS song_artists (
    song_id TEXT NOT NULL REFERENCES songs(id) ON DELETE CASCADE,
    artist_id TEXT NOT NULL REFERENCES artists(id) ON DELETE CASCADE,
    PRIMARY KEY (song_id, artist_id)
);

CREATE TABLE IF NOT EXISTS song_albums (
    song_id TEXT NOT NULL REFERENCES songs(id) ON DELETE CASCADE,
    album_id TEXT NOT NULL REFERENCES albums(id) ON DELETE CASCADE,
    position INTEGER,
    PRIMARY KEY (song_id, album_id)
);

CREATE TABLE IF NOT EXISTS playlists (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    browse_id TEXT,
    thumbnail_url TEXT NOT NULL DEFAULT '',
    created_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS playlist_songs (
    playlist_id INTEGER NOT NULL REFERENCES playlists(id) ON DELETE CASCADE,
    song_id TEXT NOT NULL REFERENCES songs(id) ON DELETE CASCADE,
    position INTEGER NOT NULL,
    PRIMARY KEY (playlist_id, song_id)
);

CREATE TABLE IF NOT EXISTS audio_formats (
    song_id TEXT PRIMARY KEY REFERENCES songs(id) ON DELETE CASCADE,
    itag INTEGER NOT NULL DEFAULT 0,
    mime_type TEXT NOT NULL DEFAULT '',
    bitrate INTEGER NOT NULL DEFAULT 0,
    content_length INTEGER NOT NULL DEFAULT 0,
    last_modified INTEGER NOT NULL DEFAULT 0,
    loudness_db REAL
);

CREATE TABLE IF NOT EXISTS lyrics (
    song_id TEXT PRIMARY KEY REFERENCES songs(id) ON DELETE CASCADE,
    plain TEXT,
    synced TEXT,
    start_offset_ms INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS play_events (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    song_id TEXT NOT NULL REFERENCES songs(id) ON DELETE CASCADE,
    played_at INTEGER NOT NULL,
    play_time_ms INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS queue_items (
    position INTEGER PRIMARY KEY,
    song_id TEXT NOT NULL REFERENCES songs(id) ON DELETE CASCADE,
    is_current INTEGER NOT NULL DEFAULT 0,
    seek_ms INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS search_history (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    query TEXT NOT NULL UNIQUE,
    searched_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS piped_sessions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    api_base_url TEXT NOT NULL,
    username TEXT NOT NULL,
    token TEXT NOT NULL,
    UNIQUE(api_base_url, username)
);

CREATE INDEX IF NOT EXISTS idx_play_events_song_id ON play_events(song_id);
CREATE INDEX IF NOT EXISTS idx_play_events_played_at ON play_events(played_at);
CREATE INDEX IF NOT EXISTS idx_playlist_songs_order ON playlist_songs(playlist_id, position);
CREATE INDEX IF NOT EXISTS idx_songs_liked_at ON songs(liked_at);
CREATE INDEX IF NOT EXISTS idx_songs_is_local ON songs(is_local);

CREATE VIRTUAL TABLE IF NOT EXISTS songs_fts USING fts5(
    title,
    artists_text,
    content='songs',
    content_rowid='rowid'
);

CREATE TRIGGER IF NOT EXISTS songs_ai AFTER INSERT ON songs BEGIN
    INSERT INTO songs_fts(rowid, title, artists_text)
    VALUES (new.rowid, new.title, new.artists_text);
END;

CREATE TRIGGER IF NOT EXISTS songs_ad AFTER DELETE ON songs BEGIN
    INSERT INTO songs_fts(songs_fts, rowid, title, artists_text)
    VALUES ('delete', old.rowid, old.title, old.artists_text);
END;

CREATE TRIGGER IF NOT EXISTS songs_au AFTER UPDATE ON songs BEGIN
    INSERT INTO songs_fts(songs_fts, rowid, title, artists_text)
    VALUES ('delete', old.rowid, old.title, old.artists_text);
    INSERT INTO songs_fts(rowid, title, artists_text)
    VALUES (new.rowid, new.title, new.artists_text);
END;
