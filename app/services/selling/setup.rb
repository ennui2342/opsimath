module Selling
  # The eBay side Mark's listings need, made once from Settings → Selling
  # (docs/SELLING.md): his account in eBay's business-policies programme,
  # then postage policies for a Large Letter and a small parcel (Royal
  # Mail 2nd class at his rates), a returns policy (none: a private
  # seller's books are sold as described, and eBay's Money Back Guarantee
  # still covers a book that isn't), a payment policy (pay at once), and a
  # stock location at his postcode. Existing opsimath ones are reused.
  class Setup
    PROGRAM = "SELLING_POLICY_MANAGEMENT".freeze
    LOCATION_KEY = "opsimath-home".freeze
    NAMES = { "large_letter" => "opsimath Large Letter", "small_parcel" => "opsimath small parcel" }.freeze
    CATEGORY_TYPES = [ { name: "ALL_EXCLUDING_MOTORS_VEHICLES" } ].freeze

    def initialize(account: EbayAccount.current, client: nil, settings: SellingSettings.current)
      @account = account
      @client = client || Ebay::SellerClient.new(account)
      @settings = settings
    end

    def run
      raise Ebay::Error, "set your postcode first" if @settings.postcode.blank?

      @client.opt_in(PROGRAM) unless @client.opted_in_programs.include?(PROGRAM)
      existing = %i[fulfillment return payment].index_with { |kind| @client.policies(kind).index_by { |p| p["name"] } }
      ids = NAMES.to_h do |key, name|
        [ key, existing[:fulfillment][name]&.dig("fulfillmentPolicyId") ||
          @client.create_policy(:fulfillment, fulfillment(name, key == "large_letter" ? @settings.large_letter_pence : @settings.small_parcel_pence)) ]
      end
      return_id = existing[:return]["opsimath returns"]&.dig("returnPolicyId") ||
                  @client.create_policy(:return, { name: "opsimath returns", marketplaceId: Ebay::SellerClient::MARKETPLACE,
                                                   categoryTypes: CATEGORY_TYPES, returnsAccepted: false })
      payment_id = existing[:payment]["opsimath payment"]&.dig("paymentPolicyId") ||
                   @client.create_policy(:payment, { name: "opsimath payment", marketplaceId: Ebay::SellerClient::MARKETPLACE,
                                                     categoryTypes: CATEGORY_TYPES, immediatePay: true })
      unless @client.location(LOCATION_KEY)
        @client.create_location(LOCATION_KEY, { location: { address: { postalCode: @settings.postcode, city: @settings.town.presence,
                                                                       country: "GB" }.compact },
                                                name: "Home", merchantLocationStatus: "ENABLED", locationTypes: [ "WAREHOUSE" ] })
      end
      @account.update!(fulfillment_policy_ids: ids, return_policy_id: return_id, payment_policy_id: payment_id, merchant_location_key: LOCATION_KEY)
    end

    private

    def fulfillment(name, pence)
      { name:, marketplaceId: Ebay::SellerClient::MARKETPLACE, categoryTypes: CATEGORY_TYPES, handlingTime: { value: 2, unit: "DAY" },
        shippingOptions: [ { optionType: "DOMESTIC", costType: "FLAT_RATE",
                             shippingServices: [ { shippingServiceCode: "UK_RoyalMailSecondClassStandard", sortOrder: 1,
                                                   shippingCost: { value: format("%.2f", pence / 100.0), currency: "GBP" } } ] } ] }
    end
  end
end
