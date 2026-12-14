require "net/http"

module Ebay
  # Mark's permission for opsimath to sell as him (docs/SELLING.md): eBay's
  # authorization-code grant. He signs in at eBay from Settings → Selling;
  # eBay sends him back with a code, exchanged here for a refresh token
  # (good for about 18 months) kept encrypted on EbayAccount, from which
  # access tokens (two hours) are made as they're needed.
  class UserAuth
    SCOPES = %w[
      https://api.ebay.com/oauth/api_scope
      https://api.ebay.com/oauth/api_scope/sell.inventory
      https://api.ebay.com/oauth/api_scope/sell.account
      https://api.ebay.com/oauth/api_scope/sell.fulfillment
      https://api.ebay.com/oauth/api_scope/commerce.identity.readonly
    ].freeze

    def initialize(env: Environment.name)
      @env = env
      @keys = Environment.keys(env)
    end

    def authorize_url(state:)
      query = { client_id: @keys[:client_id], redirect_uri: @keys[:ru_name], response_type: "code", scope: SCOPES.join(" "), state: }
      "#{Environment.host(:auth, @env)}/oauth2/authorize?#{URI.encode_www_form(query)}"
    end

    # The code eBay sent Mark back with -> the saved EbayAccount.
    def connect!(code, now: Time.current)
      tokens = token_request(grant_type: "authorization_code", code:, redirect_uri: @keys[:ru_name])
      account = EbayAccount.find_or_initialize_by(environment: @env)
      account.update!(refresh_token: tokens["refresh_token"], refresh_token_expires_at: now + tokens["refresh_token_expires_in"].to_i,
                      access_token: tokens["access_token"], access_token_expires_at: now + tokens["expires_in"].to_i - 60,
                      connected_at: now)
      account.update!(username: SellerClient.new(account).username)
      account
    end

    # A live access token for the account, renewed from its refresh token.
    def access_token(account, now: Time.current)
      return account.access_token if account.access_token.present? && account.access_token_expires_at&.after?(now)

      tokens = token_request(grant_type: "refresh_token", refresh_token: account.refresh_token, scope: SCOPES.join(" "))
      account.update!(access_token: tokens["access_token"], access_token_expires_at: now + tokens["expires_in"].to_i - 60)
      account.access_token
    end

    private

    def token_request(form)
      uri = URI("#{Environment.host(:api, @env)}/identity/v1/oauth2/token")
      request = Net::HTTP::Post.new(uri)
      request.basic_auth(@keys[:client_id], @keys[:client_secret])
      request.set_form_data(form)
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 10, read_timeout: 30) { |h| h.request(request) }
      raise Error, "eBay token request failed (#{response.code}): #{response.body.to_s[0, 300]}" unless response.is_a?(Net::HTTPSuccess)

      JSON.parse(response.body)
    end
  end
end
