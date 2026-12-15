# frozen_string_literal: true

# Set the version after which strong_migrations will start checking.
# All migrations created before this version are assumed to be safe.
StrongMigrations.start_after = 20_260_221_000_002

# Production queries stop after 15 seconds (config/database.yml), so a
# migration needs its own limits: a long index build must not be cancelled,
# but waiting on a lock must not queue every other query behind it.
# If you use PgBouncer in transaction mode, delete these lines and set timeouts
# on the database user.
StrongMigrations.lock_timeout = 10.seconds
StrongMigrations.statement_timeout = 1.hour
