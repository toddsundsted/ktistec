require "../../framework/database"

extend Ktistec::Database::Migration

up do |db|
  db.exec <<-STR
    CREATE INDEX IF NOT EXISTS idx_relationships_canonical_id
      ON relationships (id ASC)
      WHERE type = 'Relationship::Content::Canonical'
  STR
end

down do |db|
  db.exec <<-STR
    DROP INDEX IF EXISTS idx_relationships_canonical_id
  STR
end
