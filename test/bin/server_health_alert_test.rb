# frozen_string_literal: true

require "test_helper"
require "open3"

# Runs the host script against a fake docker, kernel log and curl. The script
# needs Linux (/proc) as a whole, so most tests call its functions.
class ServerHealthAlertTest < ActiveSupport::TestCase
  SCRIPT = Rails.root.join("bin/server-health-alert")
  FUNCTIONS = SCRIPT.read.split("\nif [ \"${1:-}\" = \"--test\" ]").first
  PRINT_FAILURES = %([ "${#failures[@]}" -eq 0 ] || printf '%s\\n' "${failures[@]}")

  test "running accessories produce no failures" do
    assert_empty accessory_failures
  end

  test "a missing, stopped or unhealthy accessory is reported by name" do
    assert_equal ["containers: moneygun-db is missing"], accessory_failures("missing", "moneygun-db")
    assert_equal ["containers: moneygun-db_backup is not running"], accessory_failures("stopped", "moneygun-db_backup")
    assert_equal ["containers: moneygun-db health status is unhealthy"], accessory_failures("unhealthy", "moneygun-db")
  end

  test "the containers it looks for are the ones config/deploy.yml starts" do
    deploy = YAML.load(Rails.root.join("config/deploy.yml").read.gsub(/^<%.*%>$/, "").gsub(/<%=.*?%>/, "value"))

    assert_equal deploy["service"], bash("echo \"$APP_SERVICE\"").sole
    assert_equal deploy["servers"].keys, bash("echo \"$APP_ROLES\"").sole.split
    assert_equal deploy["accessories"].keys.map { "#{deploy['service']}-#{it}" }, bash("echo \"$ACCESSORY_CONTAINERS\"").sole.split
  end

  test "a Ruby crash in an app container or a kernel segfault is reported, the container's log line is not" do
    assert_empty crash_failures(logs: "Started GET /up\nCompleted 200 OK")
    assert_equal ["crash: moneygun-web-abc logged a Ruby or native crash in the last 10 minutes; see docker logs for [BUG]"],
                 crash_failures(logs: "/usr/local/lib/ruby/vips.rb:12: [BUG] Segmentation fault at 0x0000000000000000")
    assert_equal ["crash: kernel reported a segfault: clamd[812]: segfault at 0 ip 00007f in libclamav.so"],
                 crash_failures(kernel: "clamd[812]: segfault at 0 ip 00007f in libclamav.so")
  end

  test "a 500 is reported by page, without its path or message, and a deliberate 503 is not" do
    line = "method=GET path=/records/SECRET format=html controller=%s action=%s status=%d allocations=9 duration=12.3 error='KeyError: secret' request_id=abc"

    assert_empty request_failures(format(line, "Admin::ReportsController", "new", 503), format(line, "UsersController", "show", 200))
    assert_equal ["requests: answered 500 in the last 10 minutes: Admin::ReportsController#new, UsersController#show"],
                 request_failures(format(line, "UsersController", "show", 500), *[format(line, "Admin::ReportsController", "new", 500)] * 2)
  end

  test "each run logs load, disk, memory and swap, so they can be looked up later" do
    files = { "/proc/loadavg" => "0.10 0.20 0.30 1/428 99", "/proc/meminfo" => "MemAvailable: 2048000 kB\nSwapTotal: 1024000 kB\nSwapFree: 921600 kB" }

    Dir.mktmpdir do |dir|
      script = FUNCTIONS
      files.each do |path, content|
        File.write(File.join(dir, File.basename(path)), "#{content}\n")
        script = script.gsub(path, File.join(dir, File.basename(path)))
      end
      output, status = Open3.capture2e({ "SERVER_HEALTH_ENV" => "/dev/null" }, "bash", "-c", script + <<~'BASH')

        logger() { printf '%s\n' "$*"; }
        df() { printf 'Filesystem 1024-blocks Used Available Capacity Mounted\n/dev/sda1 100 33 67 33%% /\n'; }
        record_host
      BASH

      assert_predicate status, :success?, output
      assert_equal "-p user.info -t host-usage load_1m=0.10 load_5m=0.20 load_15m=0.30 disk_used=33% memory_available=2000MiB swap_used=100MiB", output.chomp
    end
  end

  test "load above the limit is reported with its value" do
    over = bash(<<~BASH, "LOAD_AVERAGE_MAX" => "2")
      awk() { [[ "$*" != */proc/loadavg ]] && command awk "$@" || echo 3.50; }
      check_load
      #{PRINT_FAILURES}
    BASH

    assert_equal ["load: 5-minute average is 3.50; threshold is 2"], over
  end

  test "the webhook gets valid JSON, and its URL stays off the command line" do
    text = "moneygun on \"host\"\n\n- disk: C:\\ is\t91% full\e"
    Tempfile.create("curl") do |received|
      arguments = bash(<<~BASH, "TEXT" => text, "RECEIVED" => received.path, "ALERT_WEBHOOK_URL" => "https://hooks.example/secret")
        curl() { printf '%s\\n' "$*" >&2; cat >"$RECEIVED"; }
        send_alert "$TEXT"
      BASH

      assert_not_includes arguments.join, "hooks.example"
      assert_equal({ "text" => text.delete("\e") }, JSON.parse(File.read(received.path)))
    end
  end

  test "email takes over when the webhook fails, and with neither the alert counts as unsent" do
    smtp = { "ALERT_WEBHOOK_URL" => "https://hooks.example/secret", "SMTP_URL" => "smtp://smtp.example.com:587", "SMTP_PASSWORD" => "hunter2", "ALERT_EMAIL_TO" => "ops@example.com", "ALERT_EMAIL_FROM" => "app@example.com" }
    output = bash(<<~BASH, smtp).join("\n")
      curl() {
        cat >/dev/null
        [[ "$*" = *smtp:* ]] || return 22
        echo "email $*"
      }
      send_alert problem && echo sent
    BASH

    assert_includes output, "--mail-rcpt ops@example.com"
    assert_includes output, "sent"
    assert_not_includes output, "hunter2"
    assert_equal ["unsent"], bash("send_alert problem || echo unsent")
  end

  test "the same problem is not announced again within the hour, and is afterwards" do
    Dir.mktmpdir do |dir|
      script = <<~BASH
        record_notification one
        should_notify one && echo repeated
        should_notify two && echo different
        printf 'one 0\\n' >"$STATE_FILE"
        should_notify one && echo later
        true
      BASH

      assert_equal %w[different later], bash(script, "SERVER_HEALTH_STATE_DIR" => dir)
    end
  end

  test "the installer writes the script, its cron entry and the settings, and keeps edited settings" do
    Dir.mktmpdir do |dir|
      bin = File.join(dir, "bin").tap { Dir.mkdir(it) }
      File.write(File.join(bin, "ssh"), "#!/usr/bin/env bash\nshift\nexec $1\n", perm: 0o755)
      env = { "PATH" => "#{bin}:#{ENV.fetch('PATH')}", "DESTDIR" => File.join(dir, "host") }
      settings = File.join(dir, "host/etc/moneygun/server-health.env")
      2.times do |run|
        output, status = Open3.capture2e(env, Rails.root.join("bin/server-health-install").to_s, "root@host.example")

        assert_predicate status, :success?, output
        assert_equal SCRIPT.read, File.read(File.join(dir, "host/usr/local/bin/server-health-alert"))
        File.write(settings, "EDITED=1\n") if run.zero?
      end

      assert_equal "EDITED=1\n", File.read(settings)
      assert_includes File.read(File.join(dir, "host/etc/cron.d/moneygun-server-health-alert")), "*/5 * * * * root SERVER_HEALTH_ENV=/etc/moneygun/server-health.env"
    end
  end

  test "a failed backup listing is no alert while the dump last seen is fresh" do
    Dir.mktmpdir do |dir|
      remember_backup(dir, age_hours: 20, checked_minutes_ago: 90)

      assert_empty backup_failures(dir, listing: "aws: [ERROR]: argument of type 'NoneType' is not a container or iterable")
    end
  end

  test "a failed backup listing alerts once the dump last seen is too old, or when none was seen" do
    error = "An error occurred (SlowDown) when calling the ListObjectsV2 operation"

    Dir.mktmpdir do |dir|
      assert_equal ["backup: unable to list Postgres dumps from object storage: #{error}"], backup_failures(dir, listing: error)

      remember_backup(dir, age_hours: 40, checked_minutes_ago: 90)

      assert_equal ["backup: unable to list Postgres dumps from object storage: #{error}; the latest one seen, db.dump.gpg, is 40h old"],
                   backup_failures(dir, listing: error)
    end
  end

  test "the newest backup is remembered and listed again only after an hour" do
    listing = "2026-12-18 03:00:06 4600000 old.dump.gpg\n2026-12-19 03:00:06 4600000 new.dump.gpg"

    Dir.mktmpdir do |dir|
      assert_empty backup_failures(dir, listing:)
      assert_equal "new.dump.gpg", File.read(File.join(dir, "latest-backup.state")).split.second

      assert_empty backup_failures(dir, listing: "")
    end
  end

  test "a remembered backup past the threshold is listed again at once, so a new one clears the alert" do
    Dir.mktmpdir do |dir|
      remember_backup(dir, age_hours: 40, checked_minutes_ago: 5)

      assert_empty backup_failures(dir, listing: "2026-12-20 03:00:06 4600000 late.dump.gpg")
      assert_equal "late.dump.gpg", File.read(File.join(dir, "latest-backup.state")).split.second
    end
  end

  private

  def bash(script, env = {})
    clean = %w[APP_SERVICE APP_ROLES ACCESSORY_CONTAINERS ALERT_WEBHOOK_URL SMTP_URL].index_with(nil)
    output, status = Open3.capture2e(clean.merge("SERVER_HEALTH_ENV" => "/dev/null").merge(env), "bash", "-c", "#{FUNCTIONS}\n#{script}")

    assert_predicate status, :success?, output
    output.lines.map(&:chomp)
  end

  def remember_backup(dir, age_hours:, checked_minutes_ago:)
    now = Time.now.to_i
    File.write(File.join(dir, "latest-backup.state"), "#{now - (age_hours * 3600)} db.dump.gpg #{now - (checked_minutes_ago * 60)}\n")
  end

  # GNU date parses the listing's timestamps and macOS date can't, so every dump reads as an hour old.
  def backup_failures(dir, listing:)
    bash(<<~BASH, "SERVER_HEALTH_STATE_DIR" => dir, "BACKUP_STATE_FILE" => nil, "BACKUP_LISTING" => listing)
      docker() { [ "$1" != ps ] || echo moneygun-db_backup; }
      list_backup_dumps() {
        printf '%b\\n' "$BACKUP_LISTING"
        [[ "$BACKUP_LISTING" == *dump* ]]
      }
      date() { if [ "${2:-}" = -d ]; then echo $(($(command date -u +%s) - 3600)); else command date "$@"; fi; }
      check_backup_freshness
      #{PRINT_FAILURES}
    BASH
  end

  def request_failures(*lines)
    bash(<<~BASH, "REQUEST_LOG" => lines.join("\n"))
      journalctl() { printf '%s\\n' "$REQUEST_LOG"; }
      check_server_errors
      #{PRINT_FAILURES}
    BASH
  end

  def crash_failures(logs: "", kernel: "")
    bash(<<~BASH, "CONTAINER_LOGS" => logs, "KERNEL_LOG" => kernel)
      docker() {
        case "$1" in
          ps) [[ "$*" != *label=role=web* ]] || echo moneygun-web-abc ;;
          logs) printf '%s\\n' "$CONTAINER_LOGS" ;;
        esac
      }
      journalctl() { printf '%s\\n' "$KERNEL_LOG"; }
      check_native_crashes
      #{PRINT_FAILURES}
    BASH
  end

  def accessory_failures(state = "healthy", container = "")
    bash(<<~BASH, "FAILURE_STATE" => state, "FAILED_CONTAINER" => container)
      docker() {
        local name="${@: -1}"
        if [ "$name" = "$FAILED_CONTAINER" ]; then
          [ "$FAILURE_STATE" != missing ] || return 1
          if [ "$2" = --format ]; then
            case "$3" in
              *State.Running*) [ "$FAILURE_STATE" = stopped ] && echo false || echo true ;;
              *State.Health*) [ "$FAILURE_STATE" != unhealthy ] || echo unhealthy ;;
            esac
          fi
        elif [ "${2:-}" = --format ] && [[ "$3" = *State.Running* ]]; then
          echo true
        fi
        return 0
      }
      check_accessory_containers
      #{PRINT_FAILURES}
    BASH
  end
end
