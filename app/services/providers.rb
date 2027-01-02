# The metadata provider registry (docs/CATALOG.md, "Providers"): each
# provider declares what it can do, and callers ask the registry for the
# providers with a capability rather than naming one. The idea is
# librarium's (librarium-api/internal/providers/); unlike librarium's,
# results here stay grouped by work and are never merged across
# providers — a provider's record is kept as it came, and fields are
# chosen into the catalogue later by the enrichment machinery.
#
# Capabilities:
#   :known_editions  every edition the provider knows for a catalogued
#                    work, found via the work's ISBNs or a provider work id
#   :search_works    title + author search, one result per provider work —
#                    also how a book with no usable ISBN is identified
#                    (KnownEditionsRefresh + WorkMatcher); `complete: true`
#                    asks for every edition a provider can return with it
#   :loose_isbns     its ISBNs are sometimes on the wrong book, so a printing
#                    found by one counts only if the title or author agrees
#   :newest_by       an author's latest works, those not out yet among them
module Providers
  # One edition as a provider knows it — the shape ProviderEdition stores.
  # pub_series_*: the publisher's line it's in (ISFDB publication series).
  # series_*: its title's story series (The Snow Queen Cycle) and number.
  # author_names / author_ids: who it credits, with the provider's ids.
  Edition = Struct.new(:provider, :id, :work_id, :title, :isbn13, :isbn10, :publisher, :binding,
                       :publish_date, :language, :page_count, :cover_url, :cover_artist,
                       :pub_series_id, :pub_series_name, :pub_series_num,
                       :series_id, :series_name, :series_num, :author_names, :author_ids, keyword_init: true) do
    def isbn = isbn13.presence || (isbn10.presence && Isbn.to_13(isbn10))
  end

  # One work in a search result, with whatever editions came with it.
  Work = Struct.new(:provider, :id, :title, :authors, :first_year, :cover_url, :edition_count, :editions, :languages,
                    keyword_init: true)

  # What a provider knows for one catalogued work: the provider's id(s) for
  # the work itself, and its editions.
  KnownEditions = Struct.new(:work_ids, :editions, keyword_init: true)

  # What a provider raises when it won't answer any more today.
  class AllowanceSpent < StandardError; end

  # In rank order: the first to know something is the one believed. By name
  # here, and labelled, for whatever lists or labels providers.
  LABELS = { "isfdb" => "ISFDB", "openlibrary" => "Open Library", "googlebooks" => "Google Books" }.freeze
  NAMES = LABELS.keys.freeze
  REGISTRY = %w[Providers::Isfdb Providers::OpenLibrary Providers::GoogleBooks].freeze
  SEARCH_TIMEOUT = 20.seconds

  # Those in use: one needing a key is left out until it's set.
  def self.all = REGISTRY.map(&:constantize).select { |c| !c.respond_to?(:configured?) || c.configured? }.map(&:new)

  def self.label(name) = LABELS.fetch(name.to_s, name.to_s)

  # "ISFDB or Open Library", those in use.
  def self.listed(connector = "or") = all.map { |p| label(p.name) }.to_sentence(two_words_connector: " #{connector} ", last_word_connector: " #{connector} ")

  def self.rank(name) = NAMES.index(name.to_s) || NAMES.size

  # The identifier each provider's works are linked to a book by.
  def self.work_id_types = REGISTRY.zip(NAMES).to_h { |klass, name| [ name, klass.constantize::WORK_ID_TYPE ] }

  # A cover's addresses, largest first and the one its provider shows last
  # (HasCoverImage.fetch_again checks the others against it), and whether a picture means "no cover":
  # each provider knows its own.
  def self.cover_urls(url) = REGISTRY.map(&:constantize).select { |c| c.respond_to?(:cover_urls) }.reduce([ url ]) { |urls, c| urls.flat_map { |u| c.cover_urls(u) } }.uniq

  def self.no_cover?(bytes) = REGISTRY.map(&:constantize).any? { |c| c.respond_to?(:no_cover?) && c.no_cover?(bytes) }

  def self.find(name) = all.find { |p| p.name == name.to_s } || raise(ArgumentError, "unknown provider #{name}")

  def self.with(capability) = all.select { |p| p.capabilities.include?(capability) }

  # A book announced before it has a title: "New James S. A. Corey Novella #2",
  # "NEW ANN LECKIE 2", "Tor July 2027 Title to to be Announced" (2027-01-02).
  PLACEHOLDER = /\A(untitled\b|new\b.+\b(book|novel|novella|title)\b.*\d*\z)|\btitle\b.*\bto be (announced|confirmed)\b/i

  def self.placeholder?(title, authors)
    title.match?(PLACEHOLDER) || authors.any? { |a| "#{WorkMatcher.fold(title)} ".start_with?("new #{WorkMatcher.fold(a)} ") }
  end

  # Every provider's works for a title + author.
  def self.search_works(title:, author: nil, providers: with(:search_works), missed: [], timeout: SEARCH_TIMEOUT)
    ask(providers, missed:, timeout:) { |p| p.search_works(title:, author:) }
  end

  # An author's latest works, forthcoming ones among them, from those that can
  # list them (:newest_by).
  def self.newest_by(author, providers: with(:newest_by), missed: [], timeout: SEARCH_TIMEOUT)
    ask(providers.select { |p| p.capabilities.include?(:newest_by) }, missed:, timeout:) { |p| p.newest_by(author) }
  end

  # Asked in parallel. A provider that fails or runs over the time limit
  # contributes nothing rather than failing the search — and its name goes
  # into `missed`, so the page can say its results are missing rather than
  # look as if it has no such book (The Second Trip, 2026-11-21).
  def self.ask(providers, missed:, timeout:)
    threads = providers.map do |provider|
      Thread.new do
        [ yield(provider), true ]
      rescue StandardError => e
        Rails.logger.warn("provider search: #{provider.name} — #{e.class}: #{e.message}")
        [ [], false ]
      end
    end
    deadline = timeout.from_now
    threads.zip(providers).flat_map do |t, provider|
      unless t.join([ deadline - Time.current, 0 ].max)
        t.kill
        Rails.logger.warn("provider search: #{provider.name} — no answer within #{timeout.inspect}")
        missed << provider.name
        next []
      end
      works, answered = t.value
      missed << provider.name unless answered
      works
    end
  end
  private_class_method :ask
end
