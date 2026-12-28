# Magazines (docs/MAGAZINES.md): each with Mark's progress through its run,
# adding one from ISFDB, and a magazine's page, where issues are ticked as
# owned or wanted.
class PeriodicalsController < ApplicationController
  before_action :set_periodical, except: %i[index create]

  def index
    @runs = Periodical.order(:name).map { |p| Periodicals::Run.new(p) }
    @query = params[:q].to_s.strip
    return if @query.length < 2

    taken = Periodical.pluck(:isfdb_series_ids).flatten
    @found = Isfdb::Client.new.search_magazines(@query).reject { |m| taken.include?(m["id"]) }
  rescue Isfdb::ServiceError, Net::OpenTimeout, Net::ReadTimeout, SocketError, SystemCallError => e
    Rails.logger.warn("magazine search: #{e.class}: #{e.message}")
    flash.now[:alert] = "ISFDB's magazines aren't available just now."
  end

  def create
    ids = Array(params[:series_ids]).map { |id| Integer(id) }
    return redirect_to(periodicals_path(q: params[:q]), alert: "Tick the magazine to add.") if ids.empty?

    periodical = Periodical.new(name: params[:name].presence || params.dig(:names, ids.first.to_s), isfdb_series_ids: ids)
    return redirect_to(periodicals_path(q: params[:q]), alert: periodical.errors.full_messages.to_sentence) unless periodical.save

    begin
      Periodicals::Sync.run([ periodical ])
    rescue Periodicals::Sync::Failed => e
      periodical.destroy!
      Rails.logger.warn("adding a magazine: #{e.message}")
      return redirect_to(periodicals_path(q: params[:q]), alert: "Couldn't get its issues from ISFDB just now, so it wasn't added.")
    end
    CatalogueEvent.record(kind: "periodical", summary: "Added the magazine #{periodical.name}: #{helpers.pluralize(periodical.issues.count, 'issue')}")
    redirect_to periodical_path(periodical)
  end

  def show
    @run = Periodicals::Run.new(@periodical, show: params[:show], from: params[:from], to: params[:to],
                                             includes: { work: WorksController::CARD_INCLUDES })
    @report = Periodicals::Report.new(@periodical)
    @on_ebay = Periodicals::Offers.new(@periodical).then { |o| (o.issue_offers + o.lots).flat_map(&:issues).uniq.size }
  end

  MARKS = %w[own disown want not_wanted clear].freeze

  def mark
    issues = @periodical.issues.where(id: params[:issue_ids]).includes(work: [ :readings, :review, { editions: %i[copies edition_identifiers] } ]).in_order.to_a
    mark = params[:mark].presence_in(MARKS)
    return redirect_to(back, alert: "Tick some issues first.") if issues.empty? || mark.nil?

    notice = send(:"mark_#{mark}", issues)
    Periodicals::Collect.run(@periodical) # an issue cleared, or no longer owned, is a gap in a run he collects
    redirect_to back, notice:
  end

  # The whole run, or the range shown; again with another range, that one.
  def collect
    want = @periodical.want || @periodical.build_want
    want.update!(from_value: params[:from].to_s[/\d+/], to_value: params[:to].to_s[/\d+/])
    added = Periodicals::Collect.run(@periodical)
    CatalogueEvent.record(kind: "wanted", summary: "Collecting #{@periodical.name}, #{want.scope_name}: #{helpers.pluralize(added, 'issue')} wanted")
    redirect_to periodical_path(@periodical), notice: "Collecting #{want.scope_name}: #{helpers.pluralize(added, 'issue')} added to those wanted#{', and new ones as they come out' unless want.to_value}."
  end

  def stop
    @periodical.want&.stop!
    redirect_to periodical_path(@periodical), notice: "Stopped collecting #{@periodical.name}. Issues you wanted yourself are still wanted."
  end

  # "Which magazine is this?" answered, for a barcode just scanned.
  def barcode
    key = params[:barcode].to_s[/\A(?:977\d{7}|\d{12})\z/]
    Periodicals::Barcode.learn(@periodical, key) if key
    redirect_to add_book_path(magazine: @periodical.slug)
  end

  # The wanted issues on eBay: bargains, or all of them; or by seller.
  def ebay
    @offers = Periodicals::Offers.new(@periodical)
    @by_seller = params[:by] == "seller"
    @all = params[:show] == "all" || @by_seller
  end

  def target
    amount = params[:target_price].to_s.delete("£, ")
    pence = (BigDecimal(amount) * 100).round if amount.match?(/\A\d+(\.\d+)?\z/)
    return redirect_to(ebay_periodical_path(@periodical), alert: "That isn't a price.") if amount.present? && pence.nil?

    @periodical.update!(target_price: pence.presence)
    redirect_to ebay_periodical_path(@periodical), notice: "Saved."
  end

  private

  def set_periodical = @periodical = Periodical.find_by!(slug: params[:id])

  # The search an issue was marked from (periodicals/_found), else its page.
  def back
    from = params[:return_to].to_s
    return from if from.start_with?("/") && !from.start_with?("//")

    periodical_path(@periodical, params.permit(:show, :from, :to).to_h.compact_blank)
  end

  def mark_own(issues)
    added = Periodicals::Filing.own!(issues, printings: params[:printings]&.to_unsafe_h || {})
    record("added", "Added", added)
    "#{count(added)} added to your collection."
  end

  def mark_disown(issues)
    removed = Periodicals::Filing.disown!(issues)
    kept = issues.count(&:work)
    record("status", "Took off", removed, "not mine")
    [ "#{count(removed)} taken off your collection.", ("#{kept} read, reviewed or sold: left as #{kept == 1 ? 'it is' : 'they are'}." if kept.positive?) ].compact.join(" ")
  end

  # Only what he hasn't got: a wish on an owned issue would come back if
  # he sold it.
  def mark_want(issues) = wish(issues, "wanted", "wanted")
  def mark_not_wanted(issues) = wish(issues, "not_wanted", "marked not interested")

  def mark_clear(issues)
    said = wish(issues, nil, "cleared")
    @periodical.want ? "#{said} Any in the run you're collecting are wanted: “Not interested” leaves one out." : said
  end

  def wish(issues, value, said)
    changed = issues.reject { |i| i.status == :owned }
    PeriodicalIssue.where(id: changed.map(&:id)).update_all(wish: value, periodical_want_id: nil, updated_at: Time.current)
    record("wanted", "Wanted", changed) if value == "wanted"
    "#{count(changed)} #{said}."
  end

  def count(issues) = helpers.pluralize(issues.size, "issue")

  # One line for the lot: a hundred ticked are one change.
  def record(kind, verb, issues, note = nil)
    return if issues.empty?

    names = issues.map { |i| i.number ? "##{i.number}" : i.label || i.title }
    names = names.first(8) + [ "#{names.size - 8} more" ] if names.size > 9
    CatalogueEvent.record(kind:, summary: "#{verb} #{count(issues)} of #{@periodical.name}: #{names.to_sentence}#{" (#{note})" if note}")
  end
end
