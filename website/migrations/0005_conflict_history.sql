CREATE TABLE sync_conflict_history (
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  book_id TEXT NOT NULL,
  op_id TEXT NOT NULL,
  archived_at INTEGER NOT NULL,
  payload TEXT NOT NULL CHECK (json_valid(payload)),
  PRIMARY KEY (account_id, book_id, op_id)
);
