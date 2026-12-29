# The daily Discord message of new eBay finds (docs/BARGAIN_HUNTING.md,
# "Report"), sent after the nightly sweep: one line per find not yet
# announced — book, cover artist (★ favourite), delivered price, why it's
# a find, a link to the listing — and a link to /finds to act on them.
# A magazine's finds are one line, however many (docs/MAGAZINES.md).
# Each listing is announced once (EbayListing#notified_at); nothing is
# sent when there's nothing new.
class FindsDigest
  MAX_LINES = 25 # the rest are on /finds; Discord caps the message anyway

  def self.run(finds: Finds.all, magazines: Periodicals::Offers.with_bargains, now: Time.current)
    fresh = finds.reject { |f| f.listing.notified_at }
    issues = magazines.to_h { |m| [ m.periodical, m.bargains.reject { |o| o.listing.notified_at } ] }.reject { |_, offers| offers.empty? }
    listings = (fresh + issues.values.flatten).map { |f| f.listing.id }
    return 0 if listings.empty?

    Notifications.notify(Notifications::Event.new(
      kind: :ebay_finds, level: :info,
      title: "eBay: #{listings.size} new #{'find'.pluralize(listings.size)}",
      url: "#{Rails.application.config.x.public_url}/finds",
      description: [ *issues.map { |periodical, offers| magazine_line(periodical, offers) }, description(fresh).presence ].compact.join("\n"),
      fields: {}
    ))
    EbayListing.where(id: listings).update_all(notified_at: now)
    listings.size
  end

  def self.description(finds)
    lines = finds.first(MAX_LINES).map { |f| line(f) }
    lines << "…and #{finds.size - MAX_LINES} more" if finds.size > MAX_LINES
    lines.join("\n")
  end

  def self.line(find)
    star = find.favourite? ? "★ " : ""
    artist = find.cover.artists.first || "cover artist unknown"
    why = find.reason == :target ? "under your #{gbp(find.want.target_price)} target" : "#{(find.ratio * 100).round}% of usual #{gbp(find.median.round)}"
    why = "the only other is #{gbp(find.other.round)}" if find.reason == :spread && find.few?
    ending = find.listing.auction? && find.listing.auction_ends_at ? ", auction ends #{find.listing.auction_ends_at.strftime('%a %H:%M')}" : ""
    "#{star}**#{find.want.title}** — #{artist} · #{gbp(find.listing.total)} (#{why}#{ending}) · [eBay](#{short_url(find.listing.link)})"
  end

  ISSUES = 6

  # "**Interzone** — 14 issues you want: #94 £3.50, #95 £4.00 and 12 more; a
  # lot of 5 for £19.99 · see them"
  def self.magazine_line(periodical, offers)
    lots, singles = offers.partition(&:lot?)
    named = singles.sort_by(&:each).first(ISSUES).map { |o| "#{issue_name(o.issues.first)} #{gbp(o.each)}" }
    named << "#{singles.size - ISSUES} more" if singles.size > ISSUES
    parts = [ ("#{singles.size} #{'issue'.pluralize(singles.size)} you want: #{named.to_sentence}" if singles.any?),
              *lots.first(3).map { |o| "a lot with #{o.issues.size} you want for #{gbp(o.listing.total)}" }, ("#{lots.size - 3} more lots" if lots.size > 3) ]
    url = "#{Rails.application.config.x.public_url}/magazines/#{periodical.slug}/ebay"
    "**#{periodical.name}** — #{parts.compact.join('; ')} · [see them](#{url})"
  end

  def self.issue_name(issue) = issue.number ? "##{issue.number}" : issue.label

  # eBay's item URLs carry search-tracking parameters; the item path is
  # enough, and Discord's description limit is better spent on finds.
  def self.short_url(url) = url.to_s.split("?").first

  def self.gbp(pence) = format("£%.2f", pence / 100.0)
end
