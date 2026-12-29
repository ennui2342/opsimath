# A website covers come from, and whether it's still letting us have them.
# ISFDB hosts most of its covers, which come from its backups
# (Isfdb::ImageBackups), but for others it only links to another site:
# Amazon, Open Library, and a few small ones. One that refuses LIMIT covers in
# a row is left alone for a month, then tried with one cover; Discord is told
# once. A cover that does arrive wipes the slate, so the odd refusal of one
# picture never stops the rest (www.fantasticfiction.com, 403 for every one
# of its 20, 2026-12-29: it was asked again every night).
#
# Each refusal is a line in a file beside the cover cache, on the volume web
# and worker share: Rails.cache is each pod's own and goes with every deploy.
class CoverSource
  REFUSALS = %w[401 403 429].freeze
  LIMIT = 5
  # 429 is "too many requests": asked less, it'll answer again.
  WAIT = Hash.new(30.days).merge("429" => 1.day).freeze

  def initialize(host)
    @host = host.to_s.downcase
  end

  def resting?
    lines = refusals
    return false if lines.size < LIMIT

    code, at = lines.last.split
    Time.iso8601(at) > WAIT[code].ago
  end

  # What it answered, an HTTP code.
  def answered(code)
    return clear if code.start_with?("2")
    return unless REFUSALS.include?(code)

    Rails.logger.warn("cover source #{@host} refused us: HTTP #{code}")
    return unless path

    FileUtils.mkdir_p(File.dirname(path))
    File.open(path, "a") { |f| f.puts("#{code} #{Time.current.iso8601}") }
    notify(code) if refusals.size == LIMIT
  end

  private

  def refusals
    path ? File.readlines(path, chomp: true) : []
  rescue Errno::ENOENT
    []
  end

  def clear = path && FileUtils.rm_f(path)

  # None without a cover cache (tests), or for a host that isn't a plain name.
  def path
    dir = HasCoverImage.cover_cache_dir
    File.join(dir, "refusals", @host) if dir && @host.match?(/\A[a-z0-9][a-z0-9.-]*\z/)
  end

  def notify(code)
    Notifications.notify(Notifications::Event.new(
      kind: :covers, level: :warn, title: "#{@host} is refusing cover downloads: not asking it again until #{WAIT[code].from_now.to_date.to_fs(:long)}",
      fields: { "HTTP status" => code, "Refused in a row" => LIMIT.to_s }
    ))
  end
end
