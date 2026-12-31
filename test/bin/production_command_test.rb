# frozen_string_literal: true

require "test_helper"
require "open3"
require "shellwords"
require "tmpdir"

class ProductionCommandTest < ActiveSupport::TestCase
  setup do
    @directory = Dir.mktmpdir("production-command-")
    @root = Pathname(@directory)
    @root.join("bin").mkpath
    @lock = @root.join("lock")
    @env = { "LOCK" => @lock.to_s, "TEST_LOG" => @root.join("commands.jsonl").to_s, "RUBYOPT" => nil }
    FileUtils.cp(Rails.root.join("bin/production"), @root.join("bin/production"))
    @root.join("bin/kamal").write("#!#{RbConfig.ruby} --disable-gems\n#{MOCK_KAMAL}")
    @root.join("bin/kamal").chmod(0o755)
  end

  teardown { FileUtils.remove_entry(@directory) }

  test "pins each interactive session to the running primary web release" do
    { "console" => "bin/rails console", "dbc" => "bin/rails dbconsole", "shell" => "bash" }.each do |name, command|
      output, status = run_script(name)

      assert_predicate status, :success?, output
      acquire, lookup, execution, release = commands.last(4)

      assert_equal %w[lock acquire], acquire.first(2)
      assert_equal %w[app version --roles=web --primary --quiet], lookup
      assert_equal ["app", "exec", "--roles=web", "--primary", "--version", "a" * 40, "--interactive", command], execution
      assert_equal %w[lock release], release
      assert_not @lock.exist?
    end
  end

  test "passes Rails arguments through as one noninteractive command" do
    args = ["db:migrate", %q(puts "a b"; puts '$HOME'), "--reuse"]
    output, status = run_script("rails", *args)

    assert_predicate status, :success?, output
    execution = commands.fetch(2)

    assert_equal ["app", "exec", "--roles=web", "--primary", "--version", "a" * 40], execution[0...-1]
    assert_equal ["bin/rails", *args], Shellwords.split(execution.last)
    assert_not @lock.exist?
  end

  test "a runner command carries its operator, reason and arguments across the remote shell" do
    @env.merge!("CODEX_THREAD_ID" => "private-thread", "CLAUDECODE" => nil, "CONSOLE_REASON" => "Check $HOME's exports")
    args = [%q(puts "a b"; puts '$HOME'), "--reuse"]
    output, status = run_script("rails", "runner", *args)

    assert_predicate status, :success?, output
    assert_equal ["bin/audited-runner", "Codex", @env["CONSOLE_REASON"], *args], Shellwords.split(commands.fetch(2).last)
    assert_not @lock.exist?
  end

  test "the runner alias tells Claude Code and people apart" do
    @env.merge!("CODEX_THREAD_ID" => nil, "CLAUDECODE" => "1", "CONSOLE_USER" => "operator", "CONSOLE_REASON" => "Test")
    ["Claude Code", "operator"].each do |operator|
      output, status = run_script("rails", "r", "1 + 1")

      assert_predicate status, :success?, output
      assert_equal ["bin/audited-runner", operator, "Test", "1 + 1"], Shellwords.split(commands[-2].last)
      @env["CLAUDECODE"] = nil
    end
  end

  test "a runner command without a reason fails before taking the deploy lock" do
    [nil, "  "].each do |reason|
      @env["CONSOLE_REASON"] = reason
      output, status = run_script("rails", "runner", "1 + 1")

      assert_equal 2, status.exitstatus
      assert_includes output, "CONSOLE_REASON"
    end
    assert_empty commands
  end

  test "releases the lock without executing on missing, ambiguous or failed version lookup" do
    ["", "latest", ["a" * 40, "b" * 40].join("\n"), "a" * 40].each do |version|
      @env["APP_VERSION"] = version
      @env["VERSION_EXIT"] = "1" if version == "a" * 40
      output, status = run_script("rails", "db:migrate")

      assert_not status.success?, output
      assert_not @lock.exist?
    end
    assert_empty(commands.select { |args| args.first(2) == %w[app exec] })
  end

  test "leaves a busy lock alone" do
    @lock.mkpath
    output, status = run_script("console")

    assert_not status.success?, output
    assert_equal([%w[lock acquire]], commands.map { |args| args.first(2) })
    assert_predicate @lock, :exist?
  end

  test "preserves the command failure and retains the lock for inspection" do
    @env["APP_EXIT"] = "255"
    output, status = run_script("rails", "db:migrate")

    assert_equal 255, status.exitstatus, output
    assert_includes output, "lock status"
    assert_predicate @lock, :exist?
  end

  test "rejects missing commands and Kamal options before connecting" do
    [[], ["rails"], ["--reuse"], %w[console --reuse]].each do |args|
      output, status = run_script(*args)

      assert_equal 2, status.exitstatus, output
    end
    assert_empty commands
  end

  MOCK_KAMAL = <<~RUBY
    require "json"
    require "fileutils"
    File.open(ENV.fetch("TEST_LOG"), "a") { |file| file.puts(JSON.generate(ARGV)) }
    lock = ENV.fetch("LOCK")
    case ARGV.first(2)
    when %w[lock acquire]
      begin
        Dir.mkdir(lock)
      rescue Errno::EEXIST
        abort "production is locked"
      end
    when %w[lock release]
      FileUtils.remove_entry(lock)
    when %w[app version]
      puts ENV.fetch("APP_VERSION", "a" * 40)
      exit Integer(ENV.fetch("VERSION_EXIT", "0"))
    when %w[app exec]
      abort "missing production lock" unless Dir.exist?(lock)
      exit Integer(ENV.fetch("APP_EXIT", "0"))
    end
  RUBY

  private

  def run_script(*)
    Open3.capture2e(@env, "bash", "bin/production", *, chdir: @directory)
  end

  def commands
    path = @root.join("commands.jsonl")
    path.exist? ? path.readlines.map { |line| JSON.parse(line) } : []
  end
end
