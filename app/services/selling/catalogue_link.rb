module Selling
  # A sale book's place in the catalogue (docs/SELLING.md, "The
  # catalogue"). Every book Mark sells was his, so the catalogue keeps it,
  # as a copy of its printing's edition, and the edition shows it on eBay
  # and then sold:
  #
  # - his catalogue copy, when he's selling the one he has (The Burning
  #   Dark, 2026-12-14) — `mine: true`; it becomes sold when it sells;
  # - a copy of its own when he keeps a better one, of the same printing or
  #   another: "replaced", and replaced it stays when it sells;
  # - the edition added to the work when it isn't there (an older edition
  #   he deleted on upgrading, before "replaces" kept them), and the work
  #   too when it was never catalogued (Space Relations): owned until sold.
  #
  # What it added is noted on the sale (`catalogue_link`), so choosing
  # another printing (Identify.choose) takes it away again.
  class CatalogueLink
    SOLD = %w[sold posted].freeze

    def self.link(item, mine: nil) = new(item).link(mine:)
    def self.unlink(item) = new(item).unlink

    def initialize(item)
      @item = item
    end

    # -> the copy, or nil when the sale has no printing to link
    # `mine`: he's selling his catalogue copy, not a spare — as he said on
    # the sale's page (kept in catalogue_link) unless given.
    def link(mine: nil)
      return @item.copy if @item.copy

      card = card() or return nil
      mine = @item.catalogue_link["mine"] if mine.nil?
      added = mine ? { "mine" => true } : {}
      Work.transaction do
        work = @item.work || existing_work
        work ||= AddBook::Create.create_work(found(card)).tap { added["work"] = true }
        edition = existing_edition(work) || AddBook::Create.build_edition(work, [ card ]).tap { added["edition"] = true }
        kept = EditionHolding.copy(edition)
        copy = if mine && kept&.owned?
          kept
        else
          added["copy"] = true
          Copy.create!(edition:, disposition: replaced?(work) ? "replaced" : "owned")
        end
        copy.update!(disposition: "sold") if copy.owned? && SOLD.include?(@item.status)
        @item.update!(work:, copy:, catalogue_link: added)
        CatalogueEvent.record(kind: "selling", work:, summary: summary(work, edition, copy, added))
        ActiveRecord.after_all_transactions_commit { BookAddedJob.perform_later(work.id) } if added["work"] || added["edition"]
      end
      @item.copy
    end

    # The sale is no longer that printing: what linking added goes, and the
    # catalogue copy (when it was his) is his again.
    def unlink
      copy = @item.copy or return
      added = @item.catalogue_link
      Work.transaction do
        edition = copy.edition
        work = @item.work
        @item.update!(copy: nil, catalogue_link: added.slice("mine"))
        if added["copy"]
          copy.destroy!
        elsif copy.sold?
          copy.update!(disposition: "owned")
        end
        edition.destroy! if added["edition"] && edition.copies.reload.none? && edition.readings.none?
        work.destroy! if added["work"] && work && work.editions.reload.none?
      end
    end

    private

    # The printing chosen, as a card for AddBook::Create.
    def card
      chosen = @item.candidates.find { |c| c["provider"] == @item.provider && c["id"].to_s == @item.provider_id.to_s }
      chosen ||= { "provider" => @item.provider, "id" => @item.provider_id, "work_id" => @item.provider_work_id, "title" => @item.title,
                   "publisher" => @item.publisher, "publish_date" => @item.publish_date, "binding" => @item.binding,
                   "page_count" => @item.page_count, "isbn13" => @item.isbn13, "cover_url" => @item.printing_cover_url,
                   "cover_artist" => @item.cover_artist, "author_names" => @item.author.to_s.split(" & ") }
      return nil if chosen["provider"].blank? || chosen["id"].blank?

      chosen.slice(*Providers::Edition.members.map(&:to_s))
    end

    # The work by its ISFDB title record, or — for an Open Library
    # printing — the catalogued book of that title by that author.
    def existing_work
      if @item.provider == "isfdb" && @item.provider_work_id.present?
        work = Work.joins(:work_identifiers).find_by(work_identifiers: { id_type: "isfdb_title", value: @item.provider_work_id })
        return work if work
      end
      title = TitleWords.fold(@item.title.to_s.split(":").first.to_s)
      surname = @item.author.to_s.split(" & ").first.to_s.split.last.to_s.downcase
      Work.includes(:contributors).where("lower(works.title) LIKE ?", "%#{Work.sanitize_sql_like(@item.title.to_s.split(':').first.to_s.downcase.strip)}%")
          .find { |w| TitleWords.fold(w.title.split(":").first.to_s) == title && w.contributors.any? { |c| c.name.downcase.split.last == surname } }
    end

    def existing_edition(work)
      work.editions.includes(:edition_identifiers).find do |e|
        e.edition_identifiers.any? { |i| i.id_type == @item.provider && i.value == @item.provider_id.to_s }
      end
    end

    # He keeps a copy of the book — this one, or another edition.
    def replaced?(work) = work.editions.joins(:copies).where(copies: { disposition: "owned" }).exists?

    def found(card)
      { "title" => @item.title.presence || card["title"], "authors" => Array(card["author_names"]).presence || [ @item.author ],
        "first_year" => nil,
        "provider_works" => (card["provider"] == "isfdb" && card["work_id"].present? ? [ { "provider" => "isfdb", "id" => card["work_id"] } ] : []) }
    end

    def summary(work, edition, copy, added)
      what = if added["work"] then "added the book and its #{CatalogueEvent.edition_label(edition)} edition"
      elsif added["edition"] then "added the #{CatalogueEvent.edition_label(edition)} edition"
      else "#{CatalogueEvent.edition_label(edition)}"
      end
      state = SOLD.include?(@item.status) ? "sold on eBay" : "on eBay"
      kind = copy.replaced? ? "a replaced copy" : "his copy"
      "#{work.title}: #{what} — #{kind}, #{state}"
    end
  end
end
