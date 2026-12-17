# frozen_string_literal: true

if defined?(Rack::MiniProfiler)
  Rack::MiniProfiler.config.tap do |config|
    # No speed badge, and nothing injected into any response. Profile on demand
    # instead, by adding ?pp=results, ?pp=agent (Markdown, for coding agents) or
    # ?pp=flamegraph to any URL; ?pp=help has the full list.
    config.auto_inject = false

    # The Rails railtie swaps the default MemoryStore for a FileStore that writes
    # a result file per request into tmp/miniprofiler. Results are only read back
    # moments after the request, so keep them in memory.
    config.storage = Rack::MiniProfiler::MemoryStore
    config.skip_paths = %w[/assets /letter_opener /good_job /avo /flipper]
  end
end
