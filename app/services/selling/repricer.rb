module Selling
  # Nightly: a listed book unsold for its settings' interval comes down
  # by their step, to its floor; one at its floor for `floor_days` is
  # taken off eBay and marked to donate (docs/SELLING.md, step 7). Mark
  # wants the books gone, not top prices. A book he's holding at its
  # price is left alone.
  class Repricer
    Result = Struct.new(:cut, :ended, :failed, keyword_init: true) do
      def to_s = "cut=#{cut} ended=#{ended} failed=#{failed}"
    end

    def self.run(**) = new(**).run

    def initialize(lister: Lister.new, settings: SellingSettings.current, now: Time.current)
      @lister = lister
      @settings = settings
      @now = now
    end

    def run
      result = Result.new(cut: 0, ended: 0, failed: 0)
      SaleItem.on_sale.where(price_held: false).find_each do |item|
        if item.at_floor? && item.at_floor_since && item.at_floor_since <= @now - @settings.floor_days.days
          @lister.end_listing(item)
          item.update!(status: "donate", note: "Unsold at its floor for #{@settings.floor_days} days")
          CatalogueEvent.record(kind: "sale_ended", origin: "selling", summary: "#{item.display_title}: unsold at #{gbp(item.price)} — to donate")
          result.ended += 1
        elsif due?(item)
          price = [ cut(item.price), item.floor_price.to_i ].max
          next if price >= item.price

          was = item.price
          @lister.update_price(item, price) # eBay first: a refusal leaves both as they were, cut next night
          item.reprice!(price, reason: "cut after #{@settings.cut_every_days} days", now: @now)
          # Into the morning digest's selling section (CatalogueReport): the
          # cuts went unannounced until Mark asked, 2026-12-15.
          CatalogueEvent.record(kind: "price_cut", origin: "selling", work: item.work,
                                summary: "#{item.display_title}: #{gbp(was)} → #{gbp(price)}#{price <= item.floor_price.to_i ? ' (its floor)' : ''}")
          result.cut += 1
        end
      rescue Ebay::Error => e
        item.update!(note: "eBay: #{e.message}")
        CatalogueEvent.record(kind: "price_cut_failed", origin: "selling", work: item.work,
                              summary: "#{item.display_title}: eBay refused the change — tried again tonight (#{e.message.truncate(80)})")
        result.failed += 1
      end
      result
    end

    private

    def due?(item)
      !item.at_floor? && (item.price_changed_at || item.listed_at || @now) <= @now - @settings.cut_every_days.days
    end

    # Down by the step, to the 49p or 99p below.
    def cut(pence)
      lower = (pence * (100 - @settings.cut_percent) / 100.0).floor
      pounds, rest = lower.divmod(100)
      rest >= 99 ? lower : (rest >= 49 ? pounds * 100 + 49 : [ (pounds - 1) * 100 + 99, 0 ].max)
    end

    def gbp(pence) = format("£%.2f", pence.to_i / 100.0)
  end
end
