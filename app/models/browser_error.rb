# frozen_string_literal: true

# A JavaScript error from someone's browser, reduced to places in our own code.
# Anyone can post one and AI agents read the error store, so no text from the
# report is kept beyond the error's name: frames and pages must match our own.
class BrowserError < StandardError
  SOURCE = "browser"
  # Failures of a page as a whole, which have no place in our code.
  PAGE_FAILURES = {
    "NotStarted" => "The page's JavaScript did not start",
    "TurboFrameMissing" => "A response did not contain the Turbo frame that asked for it"
  }.freeze
  MAX_FRAMES = 20
  # Every browser ends a frame with its place; the text before it differs.
  FRAME = %r{https?://[^/\s]+/assets/(?<file>[\w./@-]{1,200}\.js):(?<line>\d{1,7}):\d{1,7}\)?\s*\z}

  attr_reader :page

  # Nil when nothing in the report points at the code we serve now: a browser
  # extension, a tab still open from an older release, or a made-up report.
  def self.from(report)
    return unless report.is_a?(Hash)

    page = page_from(report["page"])
    failure = PAGE_FAILURES[report["name"]]
    return new(failure, page:) if failure

    frames = Array(report["frames"]).first(MAX_FRAMES).filter_map { frame(it.to_s) }
    return if frames.empty?

    name = report["name"].to_s[/\A[A-Z][A-Za-z]{1,30}Error\z/] || "Error"
    new("#{name} in #{place(frames)}", frames, page:)
  end

  def self.frame(text)
    match = FRAME.match(text) or return
    path, digest = Propshaft::Asset.extract_path_and_digest(match[:file])
    asset = Rails.application.assets.load_path.find(path)
    return unless asset&.fresh?(digest)

    # Solid Errors shows the source of files under app/. Libraries are one long minified line.
    file = asset.path.to_s.start_with?(Rails.root.join("app").to_s) ? asset.path : path
    "#{file}:#{match[:line]}"
  end
  private_class_method :frame

  def self.page_from(value)
    controller, action = value.to_s.split("#", 2)
    value if Rails.application.routes.routes.any? { it.defaults[:controller] == controller && it.defaults[:action] == action }
  end
  private_class_method :page_from

  def self.place(frames)
    (frames.find { it.start_with?("/") } || frames.first).delete_prefix(Rails.root.to_s).delete_prefix("/")
  end
  private_class_method :place

  def initialize(message, frames = [], page: nil)
    super(message)
    @page = page
    set_backtrace(frames)
  end
end
