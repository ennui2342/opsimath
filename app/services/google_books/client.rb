require "net/http"
require "json"

module GoogleBooks
  class ServiceError < StandardError; end

  # Thin JSON client for the Google Books API (docs/CATALOG.md, "Google
  # Books"). Needs GOOGLE_BOOKS_API_KEY. It allows 100 requests a minute, so
  # every request waits MIN_INTERVAL after the last, and so many a day: that
  # running out is told apart from failing (Providers::AllowanceSpent), and
  # whoever is asking stops for the day.
  #
  # Never the key, nor the URL holding it, in an error or a log.
  class Client
    BASE = "https://www.googleapis.com/books/v1/volumes".freeze
    USER_AGENT = "opsimath/0.1 (personal book catalogue)".freeze
    PAGE = 20 # at its maximum of 40 it drops rows without saying (40 of 71, 2026-12-30)
    MIN_INTERVAL = 1.0 # seconds between requests: at 0.7 a third were refused
    SPENT = %w[403 429].freeze

    @lock = Mutex.new
    @next_at = 0
    class << self
      # Blocks until this caller may make the next request.
      def pace(min_interval)
        wait = @lock.synchronize do
          now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          @next_at = [ @next_at, now ].max + min_interval
          @next_at - min_interval - now
        end
        sleep(wait) if wait.positive?
      end
    end

    def initialize(min_interval: MIN_INTERVAL) = @min_interval = min_interval

    def self.key = ENV["GOOGLE_BOOKS_API_KEY"].presence

    # The volumes for a query, as Google gives them.
    def search(query, start: 0, order: nil)
      params = { q: query, maxResults: PAGE, printType: "books", startIndex: start, orderBy: order, key: self.class.key }.compact
      get("#{BASE}?#{URI.encode_www_form(params)}").fetch("items", [])
    end

    private

    def get(url)
      self.class.pace(@min_interval)
      uri = URI(url)
      request = Net::HTTP::Get.new(uri, "User-Agent" => USER_AGENT)
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 15) { |h| h.request(request) }
      return JSON.parse(response.body) if response.is_a?(Net::HTTPSuccess)
      raise ServiceError, "Google Books: too many requests this minute" if response.body.to_s.include?("per minute")
      raise Providers::AllowanceSpent, "Google Books answered #{response.code}: the day's allowance is spent, or the key is refused" if SPENT.include?(response.code)

      raise ServiceError, "Google Books returned #{response.code}"
    end
  end
end
