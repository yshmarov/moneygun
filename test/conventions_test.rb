# frozen_string_literal: true

require "test_helper"

class ConventionsTest < ActiveSupport::TestCase
  test "every SVG declares the SVG namespace" do
    missing = Rails.root.glob("{app/assets/images,public}/**/*.svg").reject do |svg|
      svg.read.include?('xmlns="http://www.w3.org/2000/svg"')
    end

    assert_empty(missing.map { |svg| svg.relative_path_from(Rails.root).to_s })
  end

  test "submit buttons render as <button>" do
    offenders = Rails.root.glob("app/{views,components}/**/*.erb").select do |view|
      view.read.match?(/\w\.submit\b(?![_"'])|\.button :submit\b|\bsubmit_tag\b/)
    end

    assert_empty offenders.map { |view| view.relative_path_from(Rails.root).to_s },
                 "Use f.button (form_with) or f.button :button (simple_form). An <input type=submit> can't show the busy spinner."
  end

  test "icons keep their own inline-block display" do
    collapsed = Rails.root.glob("app/**/*.{erb,rb}").flat_map do |file|
      file.read.scan(/icon_tag[^%\n]*class:[^%\n]*["\s(]inline["\s]/).map { file.relative_path_from(Rails.root).to_s }
    end

    assert_empty collapsed.uniq, "An inline icon span ignores its size class and renders at zero width. Drop `inline`."
  end

  test "views use daisyUI 5 field classes, not daisyUI 4 ones" do
    offenders = Rails.root.glob("app/{views,components,helpers,inputs}/**/*.{erb,rb}").select do |file|
      file.read.match?(/\b(?:form-control|label-text|(?:input|select|textarea|file-input)-bordered)\b/)
    end

    assert_empty offenders.map { |file| file.relative_path_from(Rails.root).to_s },
                 "daisyUI 5 dropped form-control, label-text and *-bordered; a field is bordered by default."
  end

  test "every controller has a controller test" do
    controllers = Rails.root.join("app/controllers")
    untested = controllers.glob("**/*_controller.rb").filter_map do |controller|
      path = controller.relative_path_from(controllers).to_s
      next if path.start_with?("avo/") || path.end_with?("application_controller.rb", "base_controller.rb")

      path unless Rails.root.join("test/controllers", path.sub(/\.rb\z/, "_test.rb")).exist?
    end

    assert_empty untested, "Add test/controllers/<path>_test.rb for each controller."
  end

  # Where a mini-app meets the rest of the application. docs/mini-app-pattern.md
  # explains each, and removing the module means visiting exactly these.
  PROJECT_MANAGEMENT_TOUCHPOINTS = %w[
    app/controllers/concerns/api_access.rb
    app/helpers/organizations_helper.rb
    app/jobs/data_export/generate_job.rb
    app/models/audit_log.rb
    app/models/integrations/audit_log_representation.rb
    app/models/membership.rb
    app/models/organization.rb
    app/models/user.rb
    app/views/shared/_sidebar_links.html.erb
    config/routes/organizations.rb
  ].freeze

  test "only the listed files outside the project management module mention it" do
    mentions = Rails.root.glob("{app,lib,config/routes,config/initializers}/**/*.{rb,erb,js}").filter_map do |file|
      path = file.relative_path_from(Rails.root).to_s
      path if path.exclude?("/project_management") && file.read.match?(/project_?management/i)
    end

    assert_equal PROJECT_MANAGEMENT_TOUCHPOINTS, mentions.sort, "A mini-app stays removable when the rest of the application does not call into it. See docs/mini-app-pattern.md."
  end

  test "enums are string-backed" do
    Rails.application.eager_load!
    integer_backed = ApplicationRecord.descendants.flat_map do |model|
      model.defined_enums.filter_map { |name, mapping| "#{model.name}.#{name}" unless mapping.values.all?(String) }
    end

    assert_empty integer_backed
  end

  test "the database, its backups and CI run the same Postgres" do
    images = %w[config/deploy.yml .docker/postgres-backup/Dockerfile .github/workflows/ci.yml bin/backup-restore-test].index_with do |file|
      Rails.root.join(file).read[/\bpostgres:(\d+\.\d+)/, 1]
    end

    assert_equal 1, images.values.uniq.size, "A dump made by a newer pg_dump need not restore: #{images}"
  end

  test "tests never sleep" do
    hits = Rails.root.glob("test/**/*.rb").flat_map do |file|
      file.readlines.each_with_index.filter_map do |line, index|
        "#{file.relative_path_from(Rails.root)}:#{index + 1}" if line.match?(/^\s*(Kernel\.)?sleep\b/)
      end
    end

    assert_empty hits, "Wait on a condition instead: a Capybara matcher, travel_to, or perform_enqueued_jobs. A sleep is slow when long enough and flaky when not."
  end

  test "every coding agent reads the same project rules" do
    agents = Rails.root.join("AGENTS.md")

    assert agents.symlink? && agents.readlink.to_s == "CLAUDE.md",
           "AGENTS.md is read by Codex, Cursor and Copilot but not Claude Code, which reads CLAUDE.md: keep one file, ln -s CLAUDE.md AGENTS.md"
  end
end
