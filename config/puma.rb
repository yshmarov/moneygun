# frozen_string_literal: true

# This configuration file will be evaluated by Puma. The top-level methods that
# are invoked here are part of Puma's configuration DSL. For more information
# about methods provided by the DSL, see https://puma.io/puma/Puma/DSL.html.
#
# Puma starts a configurable number of processes (workers) and each process
# serves each request in a thread from an internal thread pool.
#
# You can control the number of workers using ENV["WEB_CONCURRENCY"]. You
# should only set this value when you want to run 2 or more workers. The
# default is already 1. You can set it to `auto` to automatically start a worker
# for each available processor.
#
# The ideal number of threads per worker depends both on how much time the
# application spends waiting for IO operations and on how much you wish to
# prioritize throughput over latency.
#
# As a rule of thumb, increasing the number of threads will increase how much
# traffic a given process can handle (throughput), but due to CRuby's
# Global VM Lock (GVL) it has diminishing returns and will degrade the
# response time (latency) of the application.
#
# The default is set to 3 threads as it's deemed a decent compromise between
# throughput and latency for the average Rails application.
#
# Active Record's `max_connections` in `database.yml` is a ceiling well above
# the thread count, not a match for it: GoodJob and Solid Cable hold
# connections beyond the request threads.
threads_count = ENV.fetch("RAILS_MAX_THREADS", 3)
threads threads_count, threads_count

# Specifies the `port` that Puma will listen on to receive requests; default is 3000.
# port ENV.fetch("PORT", 3000)
# Bind to 0.0.0.0 to allow external connections (required for Fly.io load balancer)
bind "tcp://0.0.0.0:#{ENV.fetch('PORT', 3000)}"

# Allow puma to be restarted by `bin/rails restart` command.
plugin :tmp_restart
plugin :appsignal

# Specify the PID file. Defaults to tmp/pids/server.pid in development.
# In other environments, only set the PID file if requested.
pidfile ENV["PIDFILE"] if ENV["PIDFILE"]

unless Rails.env.local?
  # WEB_CONCURRENCY is a worker count, or "auto" for one per physical core as
  # Puma itself allows. Unset, one worker: a core count read inside a container
  # is the host's, and that many workers would not fit its memory limit.
  concurrency = ENV.fetch("WEB_CONCURRENCY", "1")
  worker_count = concurrency == "auto" ? Concurrent.physical_processor_count : Integer(concurrency)
  workers worker_count

  # Zero workers is Puma's single mode, which Laravel Cloud runs by default:
  # nothing forks, and Puma warns at boot about hooks that would never run.
  if worker_count.positive?
    # Compact the heap before forking so workers share as much memory as
    # possible (copy-on-write), which is what keeps each worker's RSS low.
    before_fork do
      Process.warmup
    end

    # Skip full-mark GC while a request is running; out_of_band runs it
    # between requests instead, when it costs no latency.
    before_worker_boot do
      GC.config(rgengc_allow_full_mark: false)
    end
  end

  out_of_band do
    GC.start if GC.latest_gc_info(:need_major_by)
  end
end
