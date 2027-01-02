require "net/http"
require "json"

module Isfdb
  # Thin JSON client for ~/projects/isfdb-adapter — see that repo's README
  # for the full API contract. ISBN-keyed lookups only (per
  # docs/INTEGRATIONS.md's enrichment scope: /search's fuzzy title/author
  # matching deliberately deferred).
  class ServiceError < StandardError; end

  class Client
    def initialize(base_url: ENV.fetch("ISFDB_ADAPTER_URL"))
      @base_url = base_url
    end

    # Returns every ISFDB publication matching this ISBN, most recent
    # printing first — empty array if this ISBN isn't in the mirror at
    # all (404 — a real, expected outcome, not an error: ISFDB's coverage
    # is real but incomplete, especially for small-press and very recent
    # editions). An ISBN isn't always unique to one specific printing
    # (confirmed 2026-08-10: 565 of 1,493 of opsimath's own ISFDB-matched
    # ISBNs hit this, skewed high by how often vintage mass-market SF
    # gets reprinted under the same ISBN) — `?all=true` returns every
    # candidate rather than isfdb-adapter's own single-result default
    # (which just picks the most recent), so the caller can pick the
    # printing that actually matches other evidence already on file
    # rather than blindly trusting "newest wins." See
    # Enrichment::IsfdbEditionEnricher#best_candidate.
    def lookup_isbn(isbn)
      response = get("/isbn/#{isbn}?all=true")
      return [] if response.is_a?(Net::HTTPNotFound)

      raise ServiceError, "isfdb-adapter returned #{response.code} for isbn #{isbn}" unless response.is_a?(Net::HTTPSuccess)

      parse(response)
    end

    # Every publication ISFDB holds for the *title* this ISBN belongs to —
    # i.e. all the other printings (hardcover, mass market, book club,
    # ebook) of the same book. Edition-shaped records, same fields as
    # lookup_isbn. `[]` when the ISBN isn't in the mirror (404). Used to
    # widen the mobile snapshot's ISBN index (Mobile::SnapshotBuilder) so
    # scanning any printing resolves to a work you own, and it's the
    # natural backing for a future "switch edition" picker in the web app.
    #
    # A long-lived title's list is big (The Lord of the Rings: ~240
    # printings) and the adapter assembles each one, so this call gets a
    # longer timeout than the single-edition lookups.
    # A story series' book-length titles and those of every series inside it,
    # in series order: [{ "external_id" (title id), "position" (0 =
    # unnumbered), "title", "release_date", "cover_url", "language",
    # "authors", "type" (NOVEL, OMNIBUS…), "series_id" (the one it's filed in
    # itself) }] — nil when there's no such series. An adapter that can't nest
    # yet gives the series alone, without the last two.
    def series_volumes(id)
      response = get("/series/#{Integer(id)}/volumes?nested=true", read_timeout: 60)
      return nil if response.is_a?(Net::HTTPNotFound)

      raise ServiceError, "isfdb-adapter returned #{response.code} for series #{id}" unless response.is_a?(Net::HTTPSuccess)

      parse(response)
    end

    # These series and every one they're inside: [{ "id", "name",
    # "parent_id", "parent_position" }]. nil from an adapter without it.
    def series_parents(ids)
      uri = URI.join(@base_url, "/series/parents")
      request = Net::HTTP::Post.new(uri, "Content-Type" => "application/json")
      request.body = { ids: ids.map { |id| Integer(id) } }.to_json
      response = Net::HTTP.start(uri.host, uri.port, open_timeout: 5, read_timeout: 60) { |http| http.request(request) }
      return nil if response.is_a?(Net::HTTPNotFound) || response.is_a?(Net::HTTPMethodNotAllowed)
      raise ServiceError, "isfdb-adapter returned #{response.code} for series parents" unless response.is_a?(Net::HTTPSuccess)

      parse(response)["series"]
    end

    # Printings a US mass-market UPC add-on can identify (UpcLookup), both
    # publisher conventions — /isbn/addon, or /isbn/middle (digits 5-9
    # only) on an adapter without it.
    def isbns_for_addon(digits)
      response = get("/isbn/addon/#{digits}", read_timeout: 60)
      return isbns_with_middle(digits) if response.is_a?(Net::HTTPNotFound)
      raise ServiceError, "isfdb-adapter returned #{response.code} for add-on #{digits}" unless response.is_a?(Net::HTTPSuccess)

      parse(response)
    end

    # Printings whose ISBN has these five digits in the middle — a US
    # mass-market UPC add-on (UpcLookup). isfdb-adapter raw printing hashes.
    def isbns_with_middle(digits)
      response = get("/isbn/middle/#{digits}", read_timeout: 30)
      raise ServiceError, "isfdb-adapter returned #{response.code} for ISBN middle #{digits}" unless response.is_a?(Net::HTTPSuccess)

      parse(response)
    end

    # Every printing of a title and its same-language variant family —
    # isfdb-adapter raw printing hashes; [] for an unknown title.
    def title_editions(title_id)
      response = get("/titles/#{Integer(title_id)}/editions", read_timeout: 60)
      return [] if response.is_a?(Net::HTTPNotFound)

      raise ServiceError, "isfdb-adapter returned #{response.code} for title #{title_id} editions" unless response.is_a?(Net::HTTPSuccess)

      parse(response)
    end

    # A title's main (parent) title and its variants: { "main" => { "id",
    # "title" }, "variants" => [{ "id", "title", "language" }] } — nil if
    # there's no such title.
    def title(title_id)
      response = get("/titles/#{Integer(title_id)}", read_timeout: 30)
      return nil if response.is_a?(Net::HTTPNotFound)

      raise ServiceError, "isfdb-adapter returned #{response.code} for title #{title_id}" unless response.is_a?(Net::HTTPSuccess)

      parse(response)
    end

    # A publisher's line (ISFDB publication series) and every printing in
    # it, in number order: { "id", "name", "publications" => [...] }. nil
    # when there's no such line, or the mirror hasn't imported line names
    # yet (isfdb-adapter answers 503 until it has).
    def publication_series(id)
      response = get("/pubseries/#{Integer(id)}", read_timeout: 60)
      return nil if response.is_a?(Net::HTTPNotFound) || response.is_a?(Net::HTTPServiceUnavailable)

      raise ServiceError, "isfdb-adapter returned #{response.code} for publication series #{id}" unless response.is_a?(Net::HTTPSuccess)

      parse(response)
    end

    # Magazines by name: [{ "id", "name", "parent" => { "id", "name" },
    # "publication_count", "first_year", "last_year" }]. ISFDB files one that
    # changed its name as several, under one parent.
    def search_magazines(name, limit: 20)
      response = get("/magazines/search?#{URI.encode_www_form(q: name, limit:)}", read_timeout: 30)
      raise ServiceError, "isfdb-adapter returned #{response.code} for magazine search" unless response.is_a?(Net::HTTPSuccess)

      parse(response)
    end

    # Every publication of a magazine's every issue: { "id", "name",
    # "publications" => [{ "id", "title", "date", "binding", "note", … }] }.
    # nil when ISFDB has no such magazine.
    def magazine_issues(id)
      response = get("/magazines/#{Integer(id)}/issues", read_timeout: 60)
      return nil if response.is_a?(Net::HTTPNotFound)

      raise ServiceError, "isfdb-adapter returned #{response.code} for magazine #{id}" unless response.is_a?(Net::HTTPSuccess)

      parse(response)
    end

    def lookup_editions(isbn)
      response = get("/isbn/#{isbn}/editions", read_timeout: 30)
      return [] if response.is_a?(Net::HTTPNotFound)

      raise ServiceError, "isfdb-adapter returned #{response.code} for isbn #{isbn} editions" unless response.is_a?(Net::HTTPSuccess)

      parse(response)
    end

    # Every award ISFDB records, with its categories (docs/LISTS.md):
    # [{ "id", "name", "short_name", "categories" => [{ "id", "name", "entries" }] }].
    def award_types
      response = get("/awards", read_timeout: 60)
      raise ServiceError, "isfdb-adapter returned #{response.code} for awards" unless response.is_a?(Net::HTTPSuccess)

      parse(response)
    end

    # One award category, every year: { "name", "award" => { "name" },
    # "entries" => [{ "year", "status", "title", "author", "title_id",
    # "main_title_id", "type" }] }. nil if there's no such category.
    def award_category(id)
      response = get("/awards/categories/#{Integer(id)}", read_timeout: 60)
      return nil if response.is_a?(Net::HTTPNotFound)
      raise ServiceError, "isfdb-adapter returned #{response.code} for award category #{id}" unless response.is_a?(Net::HTTPSuccess)

      parse(response)
    end

    # isfdb-adapter's freetext /search — title and author words matched
    # separately, every edition of each matched title (up to
    # editions_per_title), in the /isbn shape. [] when nothing matches.
    # `limit` counts rows (printings), not titles — a title with many
    # printings can crowd the rest out, so callers wanting breadth raise it.
    def search(query, limit: 60, editions_per_title: 30)
      response = get("/search?#{URI.encode_www_form(q: query, limit:, editions_per_title:)}", read_timeout: 30)
      raise ServiceError, "isfdb-adapter returned #{response.code} for search" unless response.is_a?(Net::HTTPSuccess)

      parse(response)
    end

    # ISFDB authors whose canonical name contains `name` (a substring
    # match, so the caller picks the exact one). [] when none.
    def search_authors(name, limit: 200)
      response = get("/authors/search?#{URI.encode_www_form(q: name, limit:)}")
      raise ServiceError, "isfdb-adapter returned #{response.code} for author search" unless response.is_a?(Net::HTTPSuccess)

      parse(response)
    end

    # One author's profile (born_date / died_date / …) without the
    # bibliography (`works=false` — building it costs ~27s for a prolific
    # author). The long timeout covers an adapter that predates
    # works=false and builds it anyway. nil if ISFDB has no such author.
    def author(author_id)
      response = get("/authors/#{author_id}?works=false", read_timeout: 60)
      return nil if response.is_a?(Net::HTTPNotFound)

      raise ServiceError, "isfdb-adapter returned #{response.code} for author #{author_id}" unless response.is_a?(Net::HTTPSuccess)

      parse(response)
    end

    # One author's bibliography: their book-length titles, [{ "_isfdb_title_id",
    # "title", "type", "language", "variant_of", "publish_year", "series",
    # "_isfdb_series_num", "cover_url", … }]. Slow for a prolific author
    # (~30s), so fetched in the background (AuthorBibliographyJob). nil if
    # ISFDB has no such author.
    def author_works(author_id)
      response = get("/authors/#{author_id}", read_timeout: 120)
      return nil if response.is_a?(Net::HTTPNotFound)

      raise ServiceError, "isfdb-adapter returned #{response.code} for author #{author_id}" unless response.is_a?(Net::HTTPSuccess)

      parse(response)["works"]
    end

    # Book-length titles first published on or after `since` (a Date) by
    # any of these ISFDB authors or their pen names (NewReleases): [{
    # "_isfdb_title_id", "title", "type", "date", "language", "variant_of",
    # "variant_of_language", "variant_of_date", "contents_first_date",
    # "matched_author_ids", "authors" => [{ "id", "name", "died_date" }] }].
    # nil from an adapter without /releases (before isfdb-adapter 2026-12-06).
    def releases(author_ids:, since:)
      uri = URI.join(@base_url, "/releases")
      request = Net::HTTP::Post.new(uri, "Content-Type" => "application/json")
      request.body = { author_ids: author_ids.map { |id| Integer(id) }, since: since.iso8601 }.to_json
      response = Net::HTTP.start(uri.host, uri.port, open_timeout: 5, read_timeout: 60) { |http| http.request(request) }
      return nil if response.is_a?(Net::HTTPNotFound) || response.is_a?(Net::HTTPMethodNotAllowed)
      raise ServiceError, "isfdb-adapter returned #{response.code} for releases" unless response.is_a?(Net::HTTPSuccess)

      parse(response)
    end

    private

    # ISFDB keeps letters outside Latin-1 as HTML entities ("Press Enter
    # &#9646;", "&#22825;&#37326;&#21916;&#23389;"). Read here, once: each
    # caller used to have to remember, and a book's title and a cover artist
    # were shown that way (2027-01-02).
    def parse(response) = decode(JSON.parse(response.body))

    def decode(value)
      case value
      when String then CGI.unescapeHTML(value)
      when Array then value.map { |v| decode(v) }
      when Hash then value.transform_values { |v| decode(v) }
      else value
      end
    end

    def get(path, read_timeout: 10)
      uri = URI.join(@base_url, path)
      Net::HTTP.start(uri.host, uri.port, open_timeout: 5, read_timeout:) do |http|
        http.request(Net::HTTP::Get.new(uri))
      end
    end
  end
end
