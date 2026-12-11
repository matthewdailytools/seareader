ALTER TABLE accounts ADD COLUMN workos_user_id TEXT;

CREATE UNIQUE INDEX accounts_by_workos_user ON accounts(workos_user_id) WHERE workos_user_id IS NOT NULL;
