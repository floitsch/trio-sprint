CREATE TABLE player_devices (
  player TEXT PRIMARY KEY REFERENCES player_links(player),
  label TEXT NOT NULL,
  last_seen TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE merge_candidates (
  id TEXT PRIMARY KEY,
  player TEXT NOT NULL UNIQUE
);

CREATE TABLE merge_requests (
  id TEXT PRIMARY KEY,
  source_player TEXT NOT NULL REFERENCES player_links(player),
  target_player TEXT NOT NULL REFERENCES player_links(player),
  source_identity TEXT NOT NULL,
  target_identity TEXT NOT NULL,
  source_devices INTEGER NOT NULL,
  target_devices INTEGER NOT NULL,
  source_name TEXT NOT NULL,
  target_name TEXT NOT NULL,
  note TEXT NOT NULL,
  state TEXT NOT NULL DEFAULT 'pending' CHECK(state IN ('pending', 'approved', 'declined')),
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  reviewed_at TEXT
);
CREATE INDEX merge_requests_source ON merge_requests(source_player, created_at);
CREATE UNIQUE INDEX merge_requests_pending_pair ON merge_requests(source_identity, target_identity)
  WHERE state = 'pending';

-- Validate and merge in the same statement so concurrent approvals cannot merge an unexpected account.
CREATE TRIGGER approve_merge_request
BEFORE UPDATE OF state ON merge_requests
WHEN OLD.state = 'pending' AND NEW.state = 'approved'
BEGIN
  SELECT RAISE(ABORT, 'Merge request accounts changed')
  WHERE OLD.source_identity = OLD.target_identity
     OR NOT EXISTS (SELECT 1 FROM player_links
       WHERE player = OLD.source_player AND identity = OLD.source_identity)
     OR NOT EXISTS (SELECT 1 FROM player_links
       WHERE player = OLD.target_player AND identity = OLD.target_identity)
     OR (SELECT COUNT(*) FROM player_links WHERE identity = OLD.source_identity) != OLD.source_devices
     OR (SELECT COUNT(*) FROM player_links WHERE identity = OLD.target_identity) != OLD.target_devices;
  UPDATE player_links SET identity = OLD.target_identity WHERE identity = OLD.source_identity;
END;

CREATE INDEX player_names_search ON player_names(name COLLATE NOCASE);
CREATE INDEX scores_name_search ON scores(name COLLATE NOCASE);
CREATE INDEX quiz_scores_name_search ON quiz_scores(name COLLATE NOCASE);
