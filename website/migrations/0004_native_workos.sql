CREATE TABLE native_workos_flows (
  id TEXT PRIMARY KEY NOT NULL,
  challenge TEXT NOT NULL,
  locale TEXT NOT NULL,
  device_name TEXT NOT NULL,
  expires_at INTEGER NOT NULL,
  browser_state TEXT,
  account_id TEXT REFERENCES accounts(id) ON DELETE CASCADE,
  rejected INTEGER NOT NULL DEFAULT 0 CHECK (rejected IN (0, 1))
);

CREATE INDEX native_workos_flows_by_expiry ON native_workos_flows(expires_at);
