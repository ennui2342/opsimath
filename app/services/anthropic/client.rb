require "net/http"
require "json"

module Anthropic
  # Claude through Anthropic's Messages API (docs/SELLING.md: reading a
  # book's photos). Hand-rolled Net::HTTP like opsimath's other clients —
  # one call shape doesn't warrant a gem. The key is the API's own, billed
  # apart from any Claude subscription: `anthropic.api_key` in the
  # credentials, or ANTHROPIC_API_KEY.
  class Client
    class Error < StandardError; end

    URL = URI("https://api.anthropic.com/v1/messages")
    VERSION = "2023-06-01"
    MODEL = "claude-sonnet-5-5"

    def self.configured? = api_key.present?

    def self.api_key = Rails.application.credentials.dig(:anthropic, :api_key).presence || ENV["ANTHROPIC_API_KEY"].presence

    def initialize(api_key: self.class.api_key, model: MODEL)
      @api_key = api_key
      @model = model
    end

    # One message answered by calling a tool, so the answer comes back as
    # the tool's input — structured, to `schema`. `content`: the user
    # turn's blocks (text and images). -> the tool input hash. The tool
    # is asked for in the prompt, not forced: claude-sonnet-5-5 doesn't
    # take tool_choice "tool" (2026-12-14).
    def structured(system:, content:, tool:, description:, schema:, max_tokens: 2000)
      raise Error, "no Anthropic API key" if @api_key.blank?

      body = { model: @model, max_tokens:, system: "#{system}\n\nAnswer only by calling the #{tool} tool, once.",
               messages: [ { role: "user", content: } ], tools: [ { name: tool, description:, input_schema: schema } ] }
      response = post(body)
      block = Array(response["content"]).find { |b| b["type"] == "tool_use" && b["name"] == tool }
      raise Error, "no #{tool} in Claude's answer (stop: #{response['stop_reason']})" unless block

      block["input"]
    end

    # An image block from JPEG/PNG bytes.
    def self.image(bytes, media_type: "image/jpeg")
      { type: "image", source: { type: "base64", media_type:, data: Base64.strict_encode64(bytes) } }
    end

    private

    def post(body)
      request = Net::HTTP::Post.new(URL, "content-type" => "application/json", "x-api-key" => @api_key,
                                         "anthropic-version" => VERSION)
      request.body = body.to_json
      response = Net::HTTP.start(URL.host, URL.port, use_ssl: true, open_timeout: 10, read_timeout: 180) { |h| h.request(request) }
      raise Error, "Anthropic returned #{response.code}: #{response.body.to_s[0, 300]}" unless response.is_a?(Net::HTTPSuccess)

      JSON.parse(response.body)
    end
  end
end
