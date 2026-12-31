# Fetches again the covers of books not out yet, weekly, whichever provider
# they came from (Mark, 2026-12-30). Before publication it's often a
# publisher's holding picture, which can't be told from a design by looking,
# and its address may stay the same when the picture changes, while the cover
# cache keeps the first one for good. Until SETTLED after publication, so the
# last change isn't missed.
#
# A changed picture replaces the old one wherever that was saved: the cache,
# and the covers of the book's editions, want and provider records. Never a
# cover Mark chose. ISFDB's own pictures come with its backups instead.
class UnreleasedCovers
  EVERY = 7.days
  SETTLED = 3.months
  PER_NIGHT = 200

  def self.run(**) = new(**).run

  def initialize(pause: 1.second, today: Date.current)
    @pause = pause
    @today = today
  end

  # -> number of covers that had changed
  def run
    due.first(PER_NIGHT).count do |url|
      sleep(@pause)
      refresh(url)
    end
  end

  # Saved, and last looked at more than a week ago.
  def due
    self.class.unreleased(@today).where.not(cover_url: [ nil, "" ]).distinct.pluck(:cover_url)
        .reject { |url| Isfdb::ImageBackups.isfdb?(url) }
        .select { |url| (at = HasCoverImage.cached_at(url)) && at < EVERY.ago }
  end

  # The printings dated ahead, or in the last SETTLED. A bare year is its
  # last day, a bare month its last.
  def self.unreleased(today = Date.current)
    since = today - SETTLED
    ProviderEdition.where("publish_date ~ '^[0-9]{4}(-[0-9]{2}){0,2}$'")
                   .where("publish_date >= ? OR publish_date IN (?)", since.iso8601, [ since.strftime("%Y-%m"), since.strftime("%Y") ])
                   .where("publish_date < '9999'")
  end

  private

  def refresh(url)
    old = HasCoverImage.cache_read(url) or return false
    old = old[:io].read
    fresh = HasCoverImage.fetch_again(url) or return false
    bytes = fresh[:io].read
    return false if bytes == old

    works = ProviderEdition.where(cover_url: url).distinct.pluck(:work_id)
    holders(works, Digest::MD5.base64digest(old)).each do |record|
      record.cover_image.attach(io: StringIO.new(bytes), filename: fresh[:filename], content_type: fresh[:content_type])
    end
    true
  end

  # What shows the old picture, by its checksum, among the books it's for: a
  # publisher uses one holding picture for several.
  def holders(work_ids, checksum)
    editions = Edition.joins(:edition_contents).where(edition_contents: { work_id: work_ids }).distinct
    records = editions.reject { |e| e.field_sources["cover_image"] == "manual" } +
              Want.where(work_id: work_ids).to_a + EnrichmentRecord.where(entity_type: "Edition", entity_id: editions.map(&:id)).to_a
    records.select { |r| r.cover_image.attached? && r.cover_image.blob.checksum == checksum }
  end
end
