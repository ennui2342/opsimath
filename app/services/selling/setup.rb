module Selling
  # The eBay side Mark's listings need, made once from Settings → Selling
  # (docs/SELLING.md): his account in eBay's business-policies programme,
  # the policies his listings use, and a stock location at his postcode.
  #
  # Each policy is one he chooses from those already on his account — his
  # postage policy is eBay's Simple Delivery (eBay prices the postage from
  # each book's parcel size and weight; Mark, 2026-12-14) — or, if he
  # chooses none, opsimath's own: Royal Mail Tracked 48 at his rates (one
  # for a Large Letter, one for a small parcel — he buys the label on eBay
  # when it sells, 2026-12-14; kept to his current rates each time he
  # sets up), no returns (a private
  # seller's books are sold as described; eBay's Money Back Guarantee
  # still covers one that isn't), pay at once. Existing opsimath ones are
  # reused.
  class Setup
    PROGRAM = "SELLING_POLICY_MANAGEMENT".freeze
    LOCATION_KEY = "opsimath-home".freeze
    NAMES = { "large_letter" => "opsimath Large Letter", "small_parcel" => "opsimath small parcel" }.freeze
    SERVICE = "UK_RoyalMailTracked".freeze # Royal Mail Tracked 48
    CATEGORY_TYPES = [ { name: "ALL_EXCLUDING_MOTORS_VEHICLES" } ].freeze

    def initialize(account: EbayAccount.current, client: nil, settings: SellingSettings.current)
      @account = account
      @client = client || Ebay::SellerClient.new(account)
      @settings = settings
    end

    # His policies on eBay, to choose from: {kind => [[name, id]]}.
    def available
      @client.opt_in(PROGRAM) unless @client.opted_in_programs.include?(PROGRAM)
      %i[fulfillment return payment].index_with { |kind| @client.policies(kind).map { |p| [ p["name"], p["#{kind}PolicyId"] ] } }
    end

    # chosen: {"large_letter" => id, "small_parcel" => id, "return" => id,
    # "payment" => id}; a blank one means opsimath's own.
    def run(chosen = {})
      raise Ebay::Error, "set your postcode first" if @settings.postcode.blank?

      @client.opt_in(PROGRAM) unless @client.opted_in_programs.include?(PROGRAM)
      existing = %i[fulfillment return payment].index_with { |kind| @client.policies(kind).index_by { |p| p["name"] } }
      ids = NAMES.to_h do |key, name|
        next [ key, chosen[key] ] if chosen[key].present? && chosen[key] != existing[:fulfillment][name]&.dig("fulfillmentPolicyId")

        policy = fulfillment(name, key == "large_letter" ? @settings.large_letter_pence : @settings.small_parcel_pence)
        if (id = existing[:fulfillment][name]&.dig("fulfillmentPolicyId"))
          @client.update_policy(:fulfillment, id, policy)
          [ key, id ]
        else
          [ key, @client.create_policy(:fulfillment, policy) ]
        end
      end
      return_id = chosen["return"].presence || existing[:return]["opsimath returns"]&.dig("returnPolicyId") ||
                  @client.create_policy(:return, { name: "opsimath returns", marketplaceId: Ebay::SellerClient::MARKETPLACE,
                                                   categoryTypes: CATEGORY_TYPES, returnsAccepted: false })
      payment_id = chosen["payment"].presence || existing[:payment]["opsimath payment"]&.dig("paymentPolicyId") ||
                   @client.create_policy(:payment, { name: "opsimath payment", marketplaceId: Ebay::SellerClient::MARKETPLACE,
                                                     categoryTypes: CATEGORY_TYPES, immediatePay: true })
      unless @client.location(LOCATION_KEY)
        @client.create_location(LOCATION_KEY, { location: { address: { postalCode: @settings.postcode, city: @settings.town.presence,
                                                                       country: "GB" }.compact },
                                                name: "Home", merchantLocationStatus: "ENABLED", locationTypes: [ "WAREHOUSE" ] })
      end
      own = NAMES.all? { |key, name| chosen[key].blank? || existing[:fulfillment][name]&.dig("fulfillmentPolicyId") == chosen[key] }
      @account.update!(fulfillment_policy_ids: ids.merge("own" => own), return_policy_id: return_id,
                       payment_policy_id: payment_id, merchant_location_key: LOCATION_KEY)
    end

    private

    def fulfillment(name, pence)
      # globalShipping (eBay's international shipping programme): off, and
      # stated — replacing a policy needs it, though creating one doesn't.
      { name:, marketplaceId: Ebay::SellerClient::MARKETPLACE, categoryTypes: CATEGORY_TYPES, handlingTime: { value: 2, unit: "DAY" },
        globalShipping: false,
        shippingOptions: [ { optionType: "DOMESTIC", costType: "FLAT_RATE",
                             shippingServices: [ { shippingServiceCode: SERVICE, sortOrder: 1,
                                                   shippingCost: { value: format("%.2f", pence / 100.0), currency: "GBP" } } ] } ] }
    end
  end
end
