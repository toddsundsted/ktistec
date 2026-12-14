PRAGMA foreign_keys=OFF;
BEGIN TRANSACTION;
CREATE TABLE options (key TEXT PRIMARY KEY, value TEXT);
CREATE TABLE migrations (id INTEGER PRIMARY KEY, name TEXT);
INSERT INTO migrations VALUES(0,'create-accounts');
INSERT INTO migrations VALUES(1,'create-sessions');
INSERT INTO migrations VALUES(2,'create-actors');
INSERT INTO migrations VALUES(3,'create-relationships');
INSERT INTO migrations VALUES(4,'create-collections');
INSERT INTO migrations VALUES(5,'create-objects');
INSERT INTO migrations VALUES(6,'create-activities');
INSERT INTO migrations VALUES(7,'create-tasks');
INSERT INTO migrations VALUES(8,'create-tags');
INSERT INTO migrations VALUES(9,'create-tag-statistics');
INSERT INTO migrations VALUES(10,'update-timeline-and-notifications');
INSERT INTO migrations VALUES(11,'create-points');
INSERT INTO migrations VALUES(12,'add-timezone');
INSERT INTO migrations VALUES(13,'add-state');
INSERT INTO migrations VALUES(14,'add-blocked-at-to-actors');
INSERT INTO migrations VALUES(15,'add-blocked-at-to-objects');
INSERT INTO migrations VALUES(16,'add-name-to-objects');
INSERT INTO migrations VALUES(17,'add-undone-at-to-activities');
INSERT INTO migrations VALUES(18,'add-index-on-attributed-to-iri-to-activities');
INSERT INTO migrations VALUES(19,'update-timeline-and-notifications');
INSERT INTO migrations VALUES(20,'add-indexes-on-actor-iri-and-target-iri-to-activities');
INSERT INTO migrations VALUES(21,'add-unique-indexes-on-actors-and-objects');
INSERT INTO migrations VALUES(22,'add-attachments-to-actors');
INSERT INTO migrations VALUES(20230108194422,'create-filter-terms');
INSERT INTO migrations VALUES(20230220152701,'add-thread-to-objects');
INSERT INTO migrations VALUES(20230227140933,'migrate-notification-types');
INSERT INTO migrations VALUES(20230227145139,'migrate-timeline-types');
INSERT INTO migrations VALUES(20230228185154,'fix-index-on-relationships');
INSERT INTO migrations VALUES(20230408122302,'rename-columns-on-collections');
INSERT INTO migrations VALUES(20231028132259,'fix-indexes-on-relationships');
INSERT INTO migrations VALUES(20231112092830,'fix-indexes-on-relationships');
INSERT INTO migrations VALUES(20231112170935,'fix-indexes-on-tasks');
INSERT INTO migrations VALUES(20231112173913,'add-index-on-sessions');
INSERT INTO migrations VALUES(20231112212330,'add-index-to-relationships');
INSERT INTO migrations VALUES(20231122145024,'add-down-at-to-actors');
INSERT INTO migrations VALUES(20231127151538,'add-index-on-iri-to-accounts');
INSERT INTO migrations VALUES(20231203124858,'migrate-notifications');
INSERT INTO migrations VALUES(20231204074106,'create-last-times');
INSERT INTO migrations VALUES(20231204140457,'migrate-account-state');
INSERT INTO migrations VALUES(20231207050349,'rename-column-on-objects');
INSERT INTO migrations VALUES(20231218135321,'add-index-on-subject-iri-to-tasks');
INSERT INTO migrations VALUES(20240118055642,'fix-indexes-on-relationships');
INSERT INTO migrations VALUES(20240119121753,'remove-index-on-created-at-from-tasks');
INSERT INTO migrations VALUES(20240630040342,'add-index-to-relationships');
INSERT INTO migrations VALUES(20241208053239,'create-translations');
INSERT INTO migrations VALUES(20241211124721,'add-language-to-accounts');
INSERT INTO migrations VALUES(20241214103109,'add-language-to-objects');
INSERT INTO migrations VALUES(20250101054127,'delete-old-notifications');
INSERT INTO migrations VALUES(20250201104126,'remove-indexes');
INSERT INTO migrations VALUES(20250708194418,'add-foreign-key-indexes');
INSERT INTO migrations VALUES(20250722140704,'create-oauth-clients');
INSERT INTO migrations VALUES(20250722140705,'create-oauth-access-tokens');
INSERT INTO migrations VALUES(20250726164700,'add-actors-username-index');
INSERT INTO migrations VALUES(20250806054107,'add-last-accessed-at-to-oauth-clients');
INSERT INTO migrations VALUES(20250813134500,'add-manual-to-oauth-clients');
INSERT INTO migrations VALUES(20250912173911,'add-sensitive-to-objects');
INSERT INTO migrations VALUES(20250913001217,'add-updated-to-objects');
INSERT INTO migrations VALUES(20251023134551,'add-shared-inbox-to-actors');
INSERT INTO migrations VALUES(20251025184317,'add-audience-to-activities-and-objects');
INSERT INTO migrations VALUES(20251031153342,'add-auto-approve-followers-to-accounts');
INSERT INTO migrations VALUES(20251031205133,'add-auto-follow-back-to-accounts');
INSERT INTO migrations VALUES(20251118203714,'add-featured-to-actors');
INSERT INTO migrations VALUES(20251208090435,'add-polls-table');
INSERT INTO migrations VALUES(20251215082458,'add-special-to-objects');
INSERT INTO migrations VALUES(20251217132359,'add-default-editor-to-accounts');
INSERT INTO migrations VALUES(20260130143000,'add-pinned-collections-to-accounts');
INSERT INTO migrations VALUES(20260202124808,'add-oauth-token-to-sessions');
INSERT INTO migrations VALUES(20260204205318,'add-quote-iri-to-objects');
INSERT INTO migrations VALUES(20260207071514,'add-instrument-iri-and-result-iri-to-activities');
INSERT INTO migrations VALUES(20260207071600,'create-quote-decisions');
INSERT INTO migrations VALUES(20260211113333,'add-quote-authorization-iri-to-objects');
INSERT INTO migrations VALUES(20260217071152,'add-index-on-instrument-iri-to-activities');
INSERT INTO migrations VALUES(20260217085347,'add-manually-approve-quotes-to-accounts');
INSERT INTO migrations VALUES(20260310155831,'make-oauth-access-token-account-id-nullable');
INSERT INTO migrations VALUES(20260420200808,'scrub-unsafe-url-schemes');
INSERT INTO migrations VALUES(20260525131631,'add-index-to-objects');
INSERT INTO migrations VALUES(20260531204813,'add-public-timeline-index');
INSERT INTO migrations VALUES(20260601181742,'add-public-timeline-index');
INSERT INTO migrations VALUES(20260607183501,'redesign-tag-indexes');
INSERT INTO migrations VALUES(20260608073127,'rekey-follow-mention');
INSERT INTO migrations VALUES(20260612215000,'reconcile-materialized-views');
INSERT INTO migrations VALUES(20260615162507,'add-timeline-index');
INSERT INTO migrations VALUES(20260616120000,'add-public-tagged-index');
INSERT INTO migrations VALUES(20260616120100,'reconcile-public-tagged');
INSERT INTO migrations VALUES(20260618140820,'drop-relationships-type-index');
INSERT INTO migrations VALUES(20260626151347,'add-verified-handle-to-actors');
INSERT INTO migrations VALUES(20260701041921,'recreate-actors-username-index-nocase');
INSERT INTO migrations VALUES(20260702111403,'create-feeds-and-feed-verdicts');
INSERT INTO migrations VALUES(20260712135009,'add-draft-and-copy-of-to-feeds');
INSERT INTO migrations VALUES(20260718052326,'remove-version-from-feeds-and-feed-verdicts');
INSERT INTO migrations VALUES(20260721095825,'add-deleted-at-indexes');
INSERT INTO migrations VALUES(20260721183245,'add-floor-to-feeds');
INSERT INTO migrations VALUES(20260825140851,'rebuild-feeds-on-the-object-clock');
INSERT INTO migrations VALUES(20260827183955,'add-slug-to-feeds');
INSERT INTO migrations VALUES(20260828064319,'add-feed-order-to-accounts');
INSERT INTO migrations VALUES(20260926094929,'create-feed-versions');
INSERT INTO migrations VALUES(20260927173454,'key-feed-verdicts-to-versions');
INSERT INTO migrations VALUES(20260929170015,'add-failure-to-feed-verdicts');
INSERT INTO migrations VALUES(20261001140656,'create-feed-questions');
INSERT INTO migrations VALUES(20261014215422,'move-feed-tasks-under-feed');
INSERT INTO migrations VALUES(20261019065700,'add-revision-to-feed-versions');
INSERT INTO migrations VALUES(20261111211151,'add-timeline-feed-to-accounts');
INSERT INTO migrations VALUES(20261117081708,'add-feed-index-on-relationships');
INSERT INTO migrations VALUES(20261204234401,'add-canonical-index-on-relationships');
CREATE TABLE accounts (
    id integer PRIMARY KEY AUTOINCREMENT,
    created_at datetime NOT NULL,
    updated_at datetime NOT NULL,
    username varchar(255) NOT NULL,
    encrypted_password varchar(255) NOT NULL,
    iri varchar(255) NOT NULL COLLATE NOCASE,
    timezone varchar(244) NOT NULL DEFAULT "",
    state text,
    language varchar(244) COLLATE NOCASE,
    auto_approve_followers BOOLEAN NOT NULL DEFAULT 0,
    auto_follow_back BOOLEAN NOT NULL DEFAULT 0,
    manually_approve_quotes BOOLEAN NOT NULL DEFAULT 1,
    default_editor TEXT,
    pinned_collections TEXT,
    feed_order TEXT,
    timeline_feed TEXT
  );
CREATE TABLE sessions (
    id integer PRIMARY KEY AUTOINCREMENT,
    created_at datetime NOT NULL,
    updated_at datetime NOT NULL,
    body_json text NOT NULL,
    session_key varchar(22) NOT NULL,
    account_id integer,
    oauth_access_token_id integer
  );
CREATE TABLE actors (
    "id" integer PRIMARY KEY AUTOINCREMENT,
    "created_at" datetime NOT NULL,
    "updated_at" datetime NOT NULL,
    "type" varchar(63) NOT NULL,
    "iri" varchar(255) NOT NULL COLLATE NOCASE,
    "username" varchar(255),
    "pem_public_key" text,
    "pem_private_key" text,
    "inbox" text,
    "outbox" text,
    "following" text,
    "followers" text,
    "name" text,
    "summary" text,
    "icon" text,
    "image" text,
    "urls" text,
    "deleted_at" datetime,
    "blocked_at" datetime,
    "attachments" text,
    "down_at" datetime,
    "shared_inbox" text,
    "featured" text,
    "verified_handle" varchar(244) COLLATE NOCASE
  );
CREATE TABLE objects (
    "id" integer PRIMARY KEY AUTOINCREMENT,
    "created_at" datetime NOT NULL,
    "updated_at" datetime NOT NULL,
    "type" varchar(63) NOT NULL,
    "iri" varchar(255) NOT NULL COLLATE NOCASE,
    "visible" boolean,
    "published" datetime,
    "attributed_to_iri" text COLLATE NOCASE,
    "in_reply_to_iri" text COLLATE NOCASE,
    "replies_iri" text,
    "to" text,
    "cc" text,
    "summary" text,
    "content" text,
    "media_type" text,
    "source" text,
    "attachments" text,
    "urls" text,
    "deleted_at" datetime,
    "blocked_at" datetime,
    "name" text,
    "thread" text COLLATE NOCASE,
    "language" varchar(244) COLLATE NOCASE,
    "sensitive" boolean DEFAULT 0,
    "updated" datetime,
    "audience" text,
    "special" text,
    "quote_iri" text COLLATE NOCASE,
    "quote_authorization_iri" text COLLATE NOCASE
  );
CREATE TABLE activities (
    "id" integer PRIMARY KEY AUTOINCREMENT,
    "created_at" datetime NOT NULL,
    "updated_at" datetime NOT NULL,
    "type" varchar(63) NOT NULL,
    "iri" varchar(255) NOT NULL COLLATE NOCASE,
    "visible" boolean,
    "published" datetime,
    "actor_iri" text COLLATE NOCASE,
    "object_iri" text COLLATE NOCASE,
    "target_iri" text COLLATE NOCASE,
    "to" text,
    "cc" text,
    "summary" text,
    "undone_at" datetime,
    "audience" text,
    "instrument_iri" text COLLATE NOCASE,
    "result_iri" text COLLATE NOCASE
  );
CREATE TABLE collections (
    id integer PRIMARY KEY AUTOINCREMENT,
    created_at datetime NOT NULL,
    updated_at datetime NOT NULL,
    iri varchar(255) NOT NULL COLLATE NOCASE,
    items_iris text,
    total_items integer,
    first_iri varchar(255),
    last_iri varchar(255),
    prev_iri varchar(255),
    next_iri varchar(255),
    current_iri varchar(255)
  );
CREATE TABLE relationships (
    id integer PRIMARY KEY AUTOINCREMENT,
    created_at datetime NOT NULL,
    updated_at datetime NOT NULL,
    type varchar(63) NOT NULL,
    from_iri varchar(255) NOT NULL COLLATE NOCASE,
    to_iri varchar(255) NOT NULL COLLATE NOCASE,
    confirmed boolean,
    visible boolean
  );
CREATE TABLE tags (
    "id" integer PRIMARY KEY AUTOINCREMENT,
    "created_at" datetime NOT NULL,
    "updated_at" datetime NOT NULL,
    "subject_iri" text NOT NULL COLLATE NOCASE,
    "type" varchar(99) NOT NULL,
    "name" varchar(99) NOT NULL COLLATE NOCASE,
    "href" text
  );
CREATE TABLE tag_statistics (
    "type" varchar(99) NOT NULL,
    "name" varchar(99) NOT NULL COLLATE NOCASE,
    "count" integer,
    PRIMARY KEY("type", "name")
  ) WITHOUT ROWID;
CREATE TABLE tasks (
    "id" integer PRIMARY KEY AUTOINCREMENT,
    "created_at" datetime NOT NULL,
    "updated_at" datetime NOT NULL,
    "type" varchar(63) NOT NULL,
    "source_iri" text COLLATE NOCASE,
    "subject_iri" text COLLATE NOCASE,
    "failures" text,
    "running" boolean DEFAULT 0,
    "complete" boolean DEFAULT 0,
    "backtrace" text,
    "next_attempt_at" datetime,
    "last_attempt_at" datetime,
    "state" text
  );
CREATE TABLE points (
    "id" integer PRIMARY KEY AUTOINCREMENT,
    "chart" varchar(63) NOT NULL,
    "timestamp" datetime NOT NULL,
    "value" integer NOT NULL
  );
CREATE TABLE filter_terms (
    "id" integer PRIMARY KEY AUTOINCREMENT,
    "created_at" datetime NOT NULL,
    "updated_at" datetime NOT NULL,
    "actor_id" integer,
    "term" text NOT NULL
  );
CREATE TABLE last_times (
    "id" integer PRIMARY KEY AUTOINCREMENT,
    "created_at" datetime NOT NULL,
    "updated_at" datetime NOT NULL,
    "timestamp" datetime NOT NULL,
    "name" varchar(63) NOT NULL,
    "account_id" integer
  );
CREATE TABLE translations (
    "id" integer PRIMARY KEY AUTOINCREMENT,
    "created_at" datetime NOT NULL,
    "updated_at" datetime NOT NULL,
    "origin_id" integer,
    "summary" text,
    "content" text,
    "name" text
  );
CREATE TABLE oauth_clients (
    "id" integer PRIMARY KEY AUTOINCREMENT,
    "created_at" datetime NOT NULL,
    "updated_at" datetime NOT NULL,
    "client_id" varchar(255) NOT NULL,
    "client_secret" varchar(255) NOT NULL,
    "client_name" varchar(255) NOT NULL,
    "redirect_uris" text NOT NULL,
    "scope" varchar(255) NOT NULL,
    "last_accessed_at" datetime,
    "manual" boolean NOT NULL DEFAULT 0
  );
CREATE TABLE oauth_access_tokens (
    "id" integer PRIMARY KEY AUTOINCREMENT,
    "created_at" datetime NOT NULL,
    "updated_at" datetime NOT NULL,
    "token" varchar(255) NOT NULL,
    "client_id" integer NOT NULL,
    "account_id" integer,
    "expires_at" datetime NOT NULL,
    "scope" varchar(255) NOT NULL
  );
CREATE TABLE polls (
    "id" integer PRIMARY KEY AUTOINCREMENT,
    "question_iri" varchar(255) NOT NULL,
    "options" text NOT NULL,
    "multiple_choice" integer NOT NULL DEFAULT 0,
    "voters_count" integer,
    "closed_at" datetime,
    "created_at" datetime NOT NULL,
    "updated_at" datetime NOT NULL
  );
CREATE TABLE quote_decisions (
    "id" integer PRIMARY KEY AUTOINCREMENT,
    "quote_authorization_iri" text COLLATE NOCASE NOT NULL,
    "interacting_object_iri" text COLLATE NOCASE,
    "interaction_target_iri" text COLLATE NOCASE,
    "decision" text NOT NULL DEFAULT 'accept',
    "created_at" datetime NOT NULL,
    "updated_at" datetime NOT NULL
  );
CREATE TABLE feeds (
    "id" integer PRIMARY KEY AUTOINCREMENT,
    "created_at" datetime NOT NULL,
    "updated_at" datetime NOT NULL,
    "owner_iri" varchar(255) NOT NULL COLLATE NOCASE,
    "name" varchar(255) NOT NULL,
    "backend" varchar(63) NOT NULL,
    "description" text,
    "examples" text,
    "params" text,
    "draft" boolean NOT NULL DEFAULT 0,
    "copy_of" integer,
    "floor" datetime,
    "slug" varchar(255),
    "version_id" integer
  );
CREATE TABLE feed_verdicts (
    "id" integer PRIMARY KEY AUTOINCREMENT,
    "created_at" datetime NOT NULL,
    "updated_at" datetime NOT NULL,
    "object_iri" varchar(255) NOT NULL COLLATE NOCASE,
    "included" boolean NOT NULL,
    "reason" text,
    "version_id" integer,
    "failure" varchar(15)
  );
CREATE TABLE feed_versions (
    "id" integer PRIMARY KEY AUTOINCREMENT,
    "created_at" datetime NOT NULL,
    "updated_at" datetime NOT NULL,
    "owner_iri" varchar(255) NOT NULL COLLATE NOCASE,
    "backend" varchar(63) NOT NULL,
    "params" text NOT NULL,
    "backfill_cursor" integer,
    "revision" varchar(63) NOT NULL DEFAULT ""
  );
CREATE TABLE feed_questions (
    "id" integer PRIMARY KEY AUTOINCREMENT,
    "created_at" datetime NOT NULL,
    "updated_at" datetime NOT NULL,
    "version_id" integer NOT NULL,
    "object_iri" varchar(255) NOT NULL COLLATE NOCASE,
    "live" boolean NOT NULL,
    "due_at" datetime NOT NULL,
    "batched" boolean NOT NULL
  );
CREATE INDEX idx_accounts_iri
    ON accounts (iri ASC);
CREATE UNIQUE INDEX idx_accounts_username
    ON accounts (username ASC);
CREATE INDEX idx_activities_actor_iri
    ON activities (actor_iri ASC);
CREATE INDEX idx_activities_instrument_iri
    ON activities (instrument_iri ASC);
CREATE UNIQUE INDEX idx_activities_iri
    ON activities (iri ASC);
CREATE INDEX idx_activities_object_iri
    ON activities (object_iri ASC);
CREATE INDEX idx_activities_target_iri
    ON activities (target_iri ASC);
CREATE INDEX idx_actors_deleted_at_iri
    ON actors (deleted_at ASC, iri ASC)
    WHERE deleted_at IS NOT NULL;
CREATE UNIQUE INDEX idx_actors_iri
    ON actors (iri ASC);
CREATE INDEX idx_actors_username
    ON actors (username COLLATE NOCASE ASC);
CREATE UNIQUE INDEX idx_collections_iri
    ON collections (iri ASC);
CREATE INDEX idx_feed_questions_batched_live_due_at
    ON feed_questions (batched ASC, live DESC, due_at ASC);
CREATE UNIQUE INDEX idx_feed_questions_version_id_object_iri
    ON feed_questions (version_id ASC, object_iri ASC)
    WHERE batched = 0;
CREATE UNIQUE INDEX idx_feed_verdicts_version_id_object_iri
    ON feed_verdicts (version_id ASC, object_iri ASC);
CREATE UNIQUE INDEX idx_feed_versions_owner_iri_backend_params_revision
    ON feed_versions (owner_iri ASC, backend ASC, params ASC, revision ASC);
CREATE INDEX idx_feeds_owner_iri
    ON feeds (owner_iri ASC);
CREATE INDEX idx_feeds_owner_iri_slug
    ON feeds (owner_iri ASC, slug ASC);
CREATE INDEX idx_feeds_version_id
    ON feeds (version_id ASC);
CREATE INDEX idx_filter_terms_actor_id
    ON filter_terms (actor_id ASC);
CREATE INDEX idx_last_times_name
    ON last_times (name ASC);
CREATE INDEX idx_oauth_access_tokens_account_id
    ON oauth_access_tokens (account_id ASC);
CREATE INDEX idx_oauth_access_tokens_client_id
    ON oauth_access_tokens (client_id ASC);
CREATE UNIQUE INDEX idx_oauth_access_tokens_token
    ON oauth_access_tokens (token ASC);
CREATE UNIQUE INDEX idx_oauth_clients_client_id
    ON oauth_clients (client_id ASC);
CREATE INDEX idx_objects_attributed_to_iri_published_id
    ON objects (attributed_to_iri ASC, published DESC, id DESC);
CREATE INDEX idx_objects_deleted_at_iri
    ON objects (deleted_at ASC, iri ASC)
    WHERE deleted_at IS NOT NULL;
CREATE INDEX idx_objects_in_reply_to_iri
    ON objects (in_reply_to_iri ASC);
CREATE UNIQUE INDEX idx_objects_iri
    ON objects (iri ASC);
CREATE INDEX idx_objects_quote_iri
    ON objects (quote_iri ASC);
CREATE INDEX idx_objects_thread
    ON objects (thread ASC);
CREATE INDEX idx_points_chart_timestamp
    ON points (chart ASC, timestamp ASC);
CREATE UNIQUE INDEX idx_polls_question_iri
    ON polls (question_iri);
CREATE INDEX idx_quote_decisions_interacting_object_iri
    ON quote_decisions (interacting_object_iri);
CREATE INDEX idx_quote_decisions_interaction_target_iri_interacting_object_iri
    ON quote_decisions (interaction_target_iri, interacting_object_iri);
CREATE UNIQUE INDEX idx_quote_decisions_quote_authorization_iri
    ON quote_decisions (quote_authorization_iri);
CREATE INDEX idx_relationships_canonical_id
    ON relationships (id ASC)
    WHERE type = 'Relationship::Content::Canonical';
CREATE INDEX idx_relationships_created_at
    ON relationships (created_at DESC);
CREATE INDEX idx_relationships_feed_from_iri_type_created_at
    ON relationships (from_iri ASC, type ASC, created_at DESC, id DESC)
    WHERE substr(type, 1, 6) = 'Feed::';
CREATE INDEX idx_relationships_from_iri_type
    ON relationships (from_iri ASC, type ASC);
CREATE INDEX idx_relationships_public_tagged_from_iri_created_at
    ON relationships (from_iri ASC, created_at ASC)
    WHERE type = 'Relationship::Content::PublicTagged';
CREATE INDEX idx_relationships_public_timeline_created_at
    ON relationships (created_at ASC)
    WHERE type = 'Relationship::Content::PublicTimeline';
CREATE UNIQUE INDEX idx_relationships_public_timeline_to_iri
    ON relationships (to_iri ASC)
    WHERE type = 'Relationship::Content::PublicTimeline';
CREATE INDEX idx_relationships_timeline_from_iri_created_at
    ON relationships (from_iri ASC, created_at DESC)
    WHERE type IN ('Relationship::Content::Timeline::Announce','Relationship::Content::Timeline::Create');
CREATE INDEX idx_relationships_to_iri
    ON relationships (to_iri ASC);
CREATE INDEX idx_sessions_oauth_access_token_id
    ON sessions (oauth_access_token_id ASC);
CREATE UNIQUE INDEX idx_sessions_session_key
    ON sessions (session_key ASC);
CREATE INDEX idx_tags_mention_href
    ON tags (href ASC)
    WHERE type = 'Tag::Mention';
CREATE INDEX idx_tags_name
    ON tags (name ASC);
CREATE INDEX idx_tags_subject_iri
    ON tags (subject_iri ASC);
CREATE INDEX idx_tasks_running_complete_backtrace
    ON tasks (running ASC, complete ASC, backtrace ASC);
CREATE INDEX idx_tasks_subject_iri
    ON tasks (subject_iri ASC);
CREATE INDEX idx_translations_origin_id
    ON translations (origin_id ASC);
COMMIT;
