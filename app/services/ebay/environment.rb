module Ebay
  # Which eBay opsimath acts on as a seller (docs/SELLING.md): production,
  # or the sandbox for trying listings out — EBAY_ENVIRONMENT, default
  # production. Each has its own developer keys and redirect name (RuName):
  # `ebay.*` in the credentials for production, `ebay_sandbox.*` for the
  # sandbox. (Bargain hunting's searches always use production's keys.)
  module Environment
    HOSTS = {
      "production" => { api: "https://api.ebay.com", auth: "https://auth.ebay.com", media: "https://apim.ebay.com",
                        identity: "https://apiz.ebay.com" },
      "sandbox" => { api: "https://api.sandbox.ebay.com", auth: "https://auth.sandbox.ebay.com",
                     media: "https://apim.sandbox.ebay.com", identity: "https://apiz.sandbox.ebay.com" }
    }.freeze

    def self.name = ENV["EBAY_ENVIRONMENT"].presence_in(HOSTS.keys) || "production"

    def self.host(kind, env = name) = HOSTS.fetch(env).fetch(kind)

    def self.keys(env = name) = Rails.application.credentials.dig(env == "sandbox" ? :ebay_sandbox : :ebay) || {}

    # Seller access needs the keys and a RuName (the redirect eBay sends
    # Mark back to, registered in eBay's developer portal).
    def self.seller_ready?(env = name) = keys(env).values_at(:client_id, :client_secret, :ru_name).all?(&:present?)
  end
end
