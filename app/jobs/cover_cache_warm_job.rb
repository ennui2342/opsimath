# Nightly, gently: every cover our printings link to on somebody else's site
# (Amazon, Open Library, a few small ones) into the cover cache, until we hold
# them all, so opsimath doesn't depend on those sites for long (Mark,
# 2026-12-29, after ISFDB and Fantastic Fiction both shut us out). First the
# books he owns or wants. 12,200 were missing of 30,200 when this went from
# those books' covers alone to all of them: a couple of weeks, then only what
# the printings refresh adds. ISFDB's own pictures come from its image backups
# (IsfdbImageBackupJob).
#
# Before them, the covers of books not out yet are looked at again
# (UnreleasedCovers): at most 200, a few minutes.
#
# One at a time, going from site to site in turn. A site that refuses is left
# alone (CoverSource); a picture that's gone is asked for again after RETRY.
class CoverCacheWarmJob < ApplicationJob
  queue_as :default

  PER_NIGHT = 1000
  DEADLINE = 45.minutes # 02:10 to 02:55: done before the busy part of the night
  PAUSE = 1.second
  RETRY = 90.days
  RAN = "last_warmed"
  OVERDUE = 3.days

  # Said in the morning digest's channel when it hasn't run lately, or ever.
  def self.warn_if_overdue
    dir = HasCoverImage.cover_cache_dir or return
    at = File.mtime(File.join(dir, RAN)) if File.exist?(File.join(dir, RAN))
    return if at && at > OVERDUE.ago

    Notifications.notify(Notifications::Event.new(kind: :covers, level: :warn, title: "Linked covers aren't being saved", fields: {},
      description: "CoverCacheWarmJob last ran #{at ? at.to_date.iso8601 : 'never'}: covers on other websites aren't being copied here."))
  end

  # -> covers fetched
  def perform(pause: PAUSE)
    started = Time.current
    Rails.logger.info("covers of books not out yet: #{UnreleasedCovers.run(pause:)} changed")
    due = missing
    tonight = due.first(PER_NIGHT)
    fetched = tonight.take_while { Time.current - started < DEADLINE }.count do |url|
      next if CoverSource.new(URI.parse(url).host).resting?

      sleep(pause)
      HasCoverImage.fetch_image(url)
    end
    FileUtils.mkdir_p(HasCoverImage.cover_cache_dir)
    FileUtils.touch(File.join(HasCoverImage.cover_cache_dir, RAN))
    Rails.logger.info("cover cache warm: #{fetched} fetched, #{due.size - fetched} still to get")
    fetched
  end

  private

  # What we don't hold, in the order to get it. The cache is listed once: the
  # NAS answers ~200 "is it there?" a second, and there are 30,000 to ask.
  def missing
    held = HasCoverImage.held_or_gone(RETRY)
    wanted = ->(scope) { linked(scope).reject { |url| held.include?(HasCoverImage.cache_key(url)) } }
    first = wanted.(ProviderEdition.where(work_id: mine))
    in_turn(first) + in_turn(wanted.(ProviderEdition.all) - first)
  end

  def mine
    Work.where(id: Copy.where(disposition: "owned").joins(edition: :edition_contents).select("edition_contents.work_id"))
        .or(Work.where(id: Want.select(:work_id))).select(:id)
  end

  def linked(printings)
    printings.where.not(cover_url: [ nil, "" ]).distinct.pluck(:cover_url)
             .select { |url| url.match?(%r{\Ahttps?://[^/\s]+/\S*\z}) && URI.parse(url).host && !Isfdb::ImageBackups.isfdb?(url) rescue false }
  end

  # One from each site, then the next from each.
  def in_turn(urls)
    urls.group_by { |url| URI.parse(url).host }.values.flat_map { |of_site| of_site.shuffle.each_with_index.to_a }.sort_by(&:last).map(&:first)
  end
end
