# Mark's eBay seller account, once he's let opsimath act for it (Settings
# → Selling → Connect eBay): the OAuth tokens (encrypted), and the
# business policies and stock location his listings use. One per eBay
# environment — production, and the sandbox for trying things out.
class EbayAccount < ApplicationRecord
  encrypts :refresh_token, :access_token

  validates :environment, inclusion: { in: %w[production sandbox] }

  def self.current(environment = Ebay::Environment.name) = find_by(environment:)

  def connected? = refresh_token.present? && (refresh_token_expires_at.nil? || refresh_token_expires_at.future?)

  def policies_ready?
    fulfillment_policy_ids.values_at("large_letter", "small_parcel").all?(&:present?) &&
      return_policy_id.present? && payment_policy_id.present? && merchant_location_key.present?
  end
end
