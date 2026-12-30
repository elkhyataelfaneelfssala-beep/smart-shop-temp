-- SMART SHOP DISPLAY — mobile media cache metadata schema v1
-- SQLite 3.24+ (partial indexes); foreign keys must be enabled per connection.
-- This file defines metadata only. Media bytes live in app-private files.

CREATE TABLE IF NOT EXISTS schema_meta (
    schema_key TEXT PRIMARY KEY,
    schema_value TEXT NOT NULL
);

INSERT OR IGNORE INTO schema_meta(schema_key, schema_value)
VALUES ('mobile_media_cache_schema_version', '1');

CREATE TABLE IF NOT EXISTS cache_owners (
    owner_id TEXT PRIMARY KEY,
    created_at TEXT NOT NULL,
    CHECK (length(owner_id) BETWEEN 1 AND 160)
);

-- One row per physical content-addressed payload within an owner namespace.
CREATE TABLE IF NOT EXISTS media_blobs (
    owner_id TEXT NOT NULL,
    sha256 TEXT NOT NULL,
    relative_path TEXT NOT NULL,
    byte_size INTEGER NOT NULL,
    created_at TEXT NOT NULL,
    verified_at TEXT NOT NULL,
    PRIMARY KEY (owner_id, sha256),
    UNIQUE (owner_id, relative_path),
    FOREIGN KEY (owner_id) REFERENCES cache_owners(owner_id) ON DELETE RESTRICT,
    CHECK (length(sha256) = 64 AND sha256 NOT GLOB '*[^0-9a-f]*'),
    CHECK (byte_size BETWEEN 1 AND 104857600),
    CHECK (length(relative_path) > 0),
    CHECK (substr(relative_path, 1, 1) <> '/'),
    CHECK (instr(relative_path, '..') = 0),
    CHECK (instr(relative_path, char(92)) = 0)
);

-- Logical asset identity and lifecycle; multiple logical assets may reference
-- the same verified blob, but only inside the same owner namespace.
CREATE TABLE IF NOT EXISTS media_assets (
    owner_id TEXT NOT NULL,
    asset_id TEXT NOT NULL,
    sha256 TEXT NOT NULL,
    mime_type TEXT NOT NULL,
    extension TEXT NOT NULL,
    byte_size INTEGER NOT NULL,
    duration_ms INTEGER,
    width_px INTEGER,
    height_px INTEGER,
    state TEXT NOT NULL,
    expires_at TEXT,
    created_at TEXT NOT NULL,
    verified_at TEXT,
    last_accessed_at TEXT,
    PRIMARY KEY (owner_id, asset_id),
    FOREIGN KEY (owner_id) REFERENCES cache_owners(owner_id) ON DELETE RESTRICT,
    FOREIGN KEY (owner_id, sha256) REFERENCES media_blobs(owner_id, sha256) ON DELETE RESTRICT,
    CHECK (length(asset_id) BETWEEN 1 AND 200),
    CHECK (mime_type IN ('image/jpeg','image/png','image/webp','video/mp4','video/webm','audio/mpeg','audio/mp4')),
    CHECK (
        (mime_type = 'image/jpeg' AND extension IN ('jpg','jpeg')) OR
        (mime_type = 'image/png' AND extension = 'png') OR
        (mime_type = 'image/webp' AND extension = 'webp') OR
        (mime_type = 'video/mp4' AND extension = 'mp4') OR
        (mime_type = 'video/webm' AND extension = 'webm') OR
        (mime_type = 'audio/mpeg' AND extension = 'mp3') OR
        (mime_type = 'audio/mp4' AND extension = 'm4a')
    ),
    CHECK (byte_size BETWEEN 1 AND 104857600),
    CHECK ((mime_type NOT IN ('video/mp4','video/webm')) OR (duration_ms IS NOT NULL AND duration_ms BETWEEN 1 AND 55000)),
    CHECK (duration_ms IS NULL OR duration_ms > 0),
    CHECK ((width_px IS NULL AND height_px IS NULL) OR
           (width_px IS NOT NULL AND height_px IS NOT NULL AND width_px > 0 AND height_px > 0)),
    CHECK (state IN ('STAGED','DOWNLOADING','VERIFIED','ACTIVE','ERROR','EXPIRED'))
);

-- Durable write-session records make interrupted staging discoverable at startup.
CREATE TABLE IF NOT EXISTS media_write_sessions (
    owner_id TEXT NOT NULL,
    write_session_id TEXT NOT NULL,
    asset_id TEXT NOT NULL,
    staging_relative_path TEXT NOT NULL,
    expected_sha256 TEXT,
    expected_byte_size INTEGER,
    actual_byte_size INTEGER NOT NULL DEFAULT 0,
    state TEXT NOT NULL,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    PRIMARY KEY (owner_id, write_session_id),
    FOREIGN KEY (owner_id) REFERENCES cache_owners(owner_id) ON DELETE RESTRICT,
    CHECK (length(write_session_id) BETWEEN 1 AND 200),
    CHECK (length(asset_id) BETWEEN 1 AND 200),
    CHECK (length(staging_relative_path) > 0),
    CHECK (substr(staging_relative_path, 1, 1) <> '/'),
    CHECK (instr(staging_relative_path, '..') = 0),
    CHECK (instr(staging_relative_path, char(92)) = 0),
    CHECK (expected_sha256 IS NULL OR
           (length(expected_sha256) = 64 AND expected_sha256 NOT GLOB '*[^0-9a-f]*')),
    CHECK (expected_byte_size IS NULL OR expected_byte_size BETWEEN 1 AND 104857600),
    CHECK (actual_byte_size BETWEEN 0 AND 104857600),
    CHECK (state IN ('OPEN','VERIFYING','COMMITTED','ABORTED','FAILED'))
);

CREATE TABLE IF NOT EXISTS playlists (
    owner_id TEXT NOT NULL,
    screen_id TEXT NOT NULL,
    playlist_id TEXT NOT NULL,
    revision INTEGER NOT NULL,
    manifest_sha256 TEXT NOT NULL,
    state TEXT NOT NULL,
    generated_at TEXT NOT NULL,
    expires_at TEXT,
    created_at TEXT NOT NULL,
    activated_at TEXT,
    PRIMARY KEY (owner_id, screen_id, playlist_id),
    UNIQUE (owner_id, screen_id, revision),
    FOREIGN KEY (owner_id) REFERENCES cache_owners(owner_id) ON DELETE RESTRICT,
    CHECK (length(screen_id) BETWEEN 1 AND 200),
    CHECK (length(playlist_id) BETWEEN 1 AND 200),
    CHECK (revision > 0),
    CHECK (length(manifest_sha256) = 64 AND manifest_sha256 NOT GLOB '*[^0-9a-f]*'),
    CHECK (state IN ('DRAFT','READY','ACTIVE','RETIRED','INVALID'))
);

CREATE TABLE IF NOT EXISTS playlist_items (
    owner_id TEXT NOT NULL,
    screen_id TEXT NOT NULL,
    playlist_id TEXT NOT NULL,
    asset_id TEXT NOT NULL,
    position INTEGER NOT NULL,
    is_required INTEGER NOT NULL DEFAULT 1,
    duration_override_ms INTEGER,
    PRIMARY KEY (owner_id, screen_id, playlist_id, position),
    UNIQUE (owner_id, screen_id, playlist_id, asset_id),
    FOREIGN KEY (owner_id, screen_id, playlist_id)
        REFERENCES playlists(owner_id, screen_id, playlist_id) ON DELETE CASCADE,
    FOREIGN KEY (owner_id, asset_id)
        REFERENCES media_assets(owner_id, asset_id) ON DELETE RESTRICT,
    CHECK (position >= 0),
    CHECK (is_required IN (0,1)),
    CHECK (duration_override_ms IS NULL OR duration_override_ms > 0)
);

CREATE INDEX IF NOT EXISTS idx_media_assets_state_lru
    ON media_assets(owner_id, state, last_accessed_at);
CREATE INDEX IF NOT EXISTS idx_media_assets_expiry
    ON media_assets(owner_id, expires_at)
    WHERE expires_at IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_media_assets_sha
    ON media_assets(owner_id, sha256);
CREATE INDEX IF NOT EXISTS idx_write_sessions_state
    ON media_write_sessions(owner_id, state, updated_at);
CREATE INDEX IF NOT EXISTS idx_playlists_screen_state
    ON playlists(owner_id, screen_id, state, revision DESC);
CREATE INDEX IF NOT EXISTS idx_playlist_items_asset
    ON playlist_items(owner_id, asset_id);
CREATE UNIQUE INDEX IF NOT EXISTS uq_one_active_playlist_per_screen
    ON playlists(owner_id, screen_id)
    WHERE state = 'ACTIVE';

-- Validate asset/blob byte count and state transitions.
CREATE TRIGGER IF NOT EXISTS trg_media_asset_blob_size_insert
BEFORE INSERT ON media_assets
FOR EACH ROW
WHEN NOT EXISTS (
    SELECT 1 FROM media_blobs b
    WHERE b.owner_id = NEW.owner_id
      AND b.sha256 = NEW.sha256
      AND b.byte_size = NEW.byte_size
)
BEGIN
    SELECT RAISE(ABORT, 'asset blob missing or byte size mismatch');
END;

CREATE TRIGGER IF NOT EXISTS trg_media_asset_blob_size_update
BEFORE UPDATE OF owner_id, sha256, byte_size ON media_assets
FOR EACH ROW
WHEN NOT EXISTS (
    SELECT 1 FROM media_blobs b
    WHERE b.owner_id = NEW.owner_id
      AND b.sha256 = NEW.sha256
      AND b.byte_size = NEW.byte_size
)
BEGIN
    SELECT RAISE(ABORT, 'asset blob missing or byte size mismatch');
END;

DROP TRIGGER IF EXISTS trg_media_asset_state_transition;

CREATE TRIGGER IF NOT EXISTS trg_media_asset_state_transition
BEFORE UPDATE OF state ON media_assets
FOR EACH ROW
WHEN NEW.state <> OLD.state AND NOT (
    (OLD.state = 'STAGED' AND NEW.state IN ('DOWNLOADING','ERROR')) OR
    (OLD.state = 'DOWNLOADING' AND NEW.state IN ('VERIFIED','ERROR')) OR
    (OLD.state = 'VERIFIED' AND NEW.state IN ('ACTIVE','EXPIRED','ERROR')) OR
    (OLD.state = 'ACTIVE' AND NEW.state IN ('VERIFIED','EXPIRED','ERROR')) OR
    (OLD.state = 'EXPIRED' AND NEW.state = 'ERROR') OR
    (OLD.state = 'ERROR' AND NEW.state = 'STAGED')
)
BEGIN
    SELECT RAISE(ABORT, 'invalid media asset state transition');
END;

CREATE TRIGGER IF NOT EXISTS trg_media_asset_no_delete_if_protected
BEFORE DELETE ON media_assets
FOR EACH ROW
WHEN EXISTS (
    SELECT 1 FROM playlist_items pi
    JOIN playlists p
      ON p.owner_id = pi.owner_id
     AND p.screen_id = pi.screen_id
     AND p.playlist_id = pi.playlist_id
    WHERE pi.owner_id = OLD.owner_id
      AND pi.asset_id = OLD.asset_id
      AND p.state IN ('READY','ACTIVE')
)
BEGIN
    SELECT RAISE(ABORT, 'asset referenced by ready or active playlist');
END;

CREATE TRIGGER IF NOT EXISTS trg_playlist_activation_guard
BEFORE UPDATE OF state ON playlists
FOR EACH ROW
WHEN NEW.state = 'ACTIVE' AND OLD.state <> 'ACTIVE'
BEGIN
    SELECT CASE WHEN NOT EXISTS (
        SELECT 1 FROM playlist_items pi
        WHERE pi.owner_id = NEW.owner_id
          AND pi.screen_id = NEW.screen_id
          AND pi.playlist_id = NEW.playlist_id
    ) THEN RAISE(ABORT, 'cannot activate an empty playlist') END;

    SELECT CASE WHEN EXISTS (
        SELECT 1
        FROM playlist_items pi
        JOIN media_assets a
          ON a.owner_id = pi.owner_id
         AND a.asset_id = pi.asset_id
        WHERE pi.owner_id = NEW.owner_id
          AND pi.screen_id = NEW.screen_id
          AND pi.playlist_id = NEW.playlist_id
          AND pi.is_required = 1
          AND (a.state NOT IN ('VERIFIED','ACTIVE') OR
               (a.expires_at IS NOT NULL AND a.expires_at <= NEW.activated_at))
    ) THEN RAISE(ABORT, 'required playlist asset is not verified or is expired') END;
END;

CREATE TRIGGER IF NOT EXISTS trg_playlist_state_transition
BEFORE UPDATE OF state ON playlists
FOR EACH ROW
WHEN NEW.state <> OLD.state AND NOT (
    (OLD.state = 'DRAFT' AND NEW.state IN ('READY','INVALID')) OR
    (OLD.state = 'READY' AND NEW.state IN ('ACTIVE','INVALID')) OR
    (OLD.state = 'ACTIVE' AND NEW.state IN ('RETIRED','INVALID'))
)
BEGIN
    SELECT RAISE(ABORT, 'invalid playlist state transition');
END;

-- Playlist composition is immutable once READY; construct a new revision instead.
CREATE TRIGGER IF NOT EXISTS trg_playlist_items_insert_guard
BEFORE INSERT ON playlist_items
FOR EACH ROW
WHEN (SELECT state FROM playlists
      WHERE owner_id=NEW.owner_id AND screen_id=NEW.screen_id
        AND playlist_id=NEW.playlist_id) <> 'DRAFT'
BEGIN
    SELECT RAISE(ABORT, 'playlist items can only be added to DRAFT playlists');
END;

CREATE TRIGGER IF NOT EXISTS trg_playlist_items_update_guard
BEFORE UPDATE ON playlist_items
FOR EACH ROW
WHEN (SELECT state FROM playlists
      WHERE owner_id=OLD.owner_id AND screen_id=OLD.screen_id
        AND playlist_id=OLD.playlist_id) <> 'DRAFT'
BEGIN
    SELECT RAISE(ABORT, 'playlist items can only be changed in DRAFT playlists');
END;

CREATE TRIGGER IF NOT EXISTS trg_playlist_items_delete_guard
BEFORE DELETE ON playlist_items
FOR EACH ROW
WHEN (SELECT state FROM playlists
      WHERE owner_id=OLD.owner_id AND screen_id=OLD.screen_id
        AND playlist_id=OLD.playlist_id) NOT IN ('DRAFT','RETIRED')
BEGIN
    SELECT RAISE(ABORT, 'playlist items can only be removed from DRAFT or RETIRED playlists');
END;

