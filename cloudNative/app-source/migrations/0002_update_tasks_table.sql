-- Remove foreign key constraint to users table since we're using Keycloak
ALTER TABLE tasks DROP CONSTRAINT IF EXISTS tasks_user_id_fkey;

-- Change user_id to VARCHAR to store Keycloak user IDs
ALTER TABLE tasks ALTER COLUMN user_id TYPE VARCHAR(255);