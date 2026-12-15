# frozen_string_literal: true

# The test suite loads db/schema.rb and never runs a migration, so a migration
# that Strong Migrations refuses only fails at deploy. This replays the new ones
# the way production will: from the base revision's schema, checks on.
namespace :db do
  desc "Replay migrations added since MIGRATION_BASE (default: merge base with origin/main) on a scratch database"
  task check_new_migrations: :environment do
    base = ENV["MIGRATION_BASE"].presence
    # A push that creates a branch reports an all-zero "before" revision.
    base = nil if base&.match?(/\A0+\z/)
    base ||= `git merge-base HEAD origin/main`.strip
    abort "db:check_new_migrations: no base revision; set MIGRATION_BASE" if base.blank?

    schema = IO.popen(["git", "show", "#{base}:db/schema.rb"], err: File::NULL, &:read)
    abort "db:check_new_migrations: cannot read db/schema.rb at #{base}" unless Process.last_status.success?

    base_version = schema[/define\(version: ([\d_]+)\)/, 1].delete("_").to_i
    added = Dir["db/migrate/*.rb"].map { File.basename(it).to_i }.select { it > base_version }
    next puts("No migrations after #{base_version}") if added.empty?

    primary = ActiveRecord::Base.connection_db_config
    scratch = ActiveRecord::DatabaseConfigurations::HashConfig.new(
      primary.env_name, "migration_check", primary.configuration_hash.merge(database: "#{primary.database}_migration_check")
    )
    ActiveRecord::Tasks::DatabaseTasks.drop(scratch)
    ActiveRecord::Tasks::DatabaseTasks.create(scratch)
    begin
      ActiveRecord::Base.establish_connection(scratch)
      ActiveRecord::Migration.suppress_messages { eval(schema, TOPLEVEL_BINDING, "#{base}:db/schema.rb") } # rubocop:disable Security/Eval
      ActiveRecord::Base.connection_pool.migration_context.migrate
      puts "Replayed #{added.size} migration(s) after #{base_version} with Strong Migrations checks"
    ensure
      ActiveRecord::Base.connection_handler.clear_all_connections!
      ActiveRecord::Tasks::DatabaseTasks.drop(scratch)
    end
  end
end
