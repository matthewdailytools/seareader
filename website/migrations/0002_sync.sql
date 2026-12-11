CREATE TABLE sync_records (
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  kind TEXT NOT NULL CHECK (kind IN ('book', 'progress', 'bookmark', 'conflict')),
  id TEXT NOT NULL,
  book_id TEXT NOT NULL,
  rev INTEGER NOT NULL CHECK (rev > 0),
  deleted INTEGER NOT NULL CHECK (deleted IN (0, 1)),
  payload TEXT NOT NULL CHECK (json_valid(payload)),
  PRIMARY KEY (account_id, kind, id)
);

CREATE INDEX sync_records_book ON sync_records(account_id, book_id, kind, deleted);

CREATE TABLE sync_events (
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  seq INTEGER NOT NULL,
  kind TEXT NOT NULL,
  id TEXT NOT NULL,
  entity TEXT CHECK (entity IS NULL OR json_valid(entity)),
  PRIMARY KEY (account_id, seq)
);

CREATE TABLE sync_receipts (
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  op_id TEXT NOT NULL,
  request_hash TEXT NOT NULL,
  nonce TEXT NOT NULL,
  result TEXT NOT NULL CHECK (json_valid(result)),
  PRIMARY KEY (account_id, op_id)
);

CREATE TABLE sync_originals (
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  book_id TEXT NOT NULL,
  object_key TEXT NOT NULL UNIQUE,
  size INTEGER NOT NULL CHECK (size > 0),
  state TEXT NOT NULL CHECK (state IN ('uploading', 'ready', 'deleting')),
  started_at INTEGER NOT NULL,
  PRIMARY KEY (account_id, book_id)
);

CREATE INDEX sync_originals_cleanup ON sync_originals(state, started_at);
