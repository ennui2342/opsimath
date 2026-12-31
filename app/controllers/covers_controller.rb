# Provider cover images, through opsimath (docs/CATALOG.md, "Cover
# proxy"): ISFDB's image server trickles each cover out at ~3 KB/s per
# connection (19–27s for one, 2026-11-12), so a page of edition cards took
# most of a minute. A cover in the cache (HasCoverImage) is served from
# disk; one that isn't is fetched into it in the background
# (CoverCacheFetchJob) while this request sends the browser to the
# provider as before — a 20s fetch would tie up one of the web server's
# few threads. An ISFDB cover is never sent for: it comes from ISFDB's image
# backups (Isfdb::ImageBackups), and until one has it the picture says
# "Cover pending". Beyond
# what we hold, only known cover hosts: this isn't an open proxy.
class CoversController < ApplicationController
  HOSTS = %w[www.isfdb.org isfdb.org covers.openlibrary.org m.media-amazon.com images-na.ssl-images-amazon.com images.amazon.com
             books.google.com].freeze

  # Book-shaped, and grey enough to read on light and dark.
  PENDING = <<~SVG.freeze
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 180" width="120" height="180" role="img" aria-label="Cover pending">
      <rect x="1.5" y="1.5" width="117" height="177" rx="6" fill="#9ca3af" fill-opacity=".12" stroke="#9ca3af" stroke-width="2" stroke-dasharray="7 5"/>
      <text x="60" y="86" text-anchor="middle" font-family="system-ui, sans-serif" font-size="22" fill="#7b8290">Cover<tspan x="60" dy="26">pending</tspan></text>
    </svg>
  SVG

  def self.proxied?(url)
    uri = URI.parse(url.to_s)
    %w[http https].include?(uri.scheme) && HOSTS.include?(uri.host)
  rescue URI::InvalidURIError
    false
  end

  def show
    url = params[:u].to_s
    if (hit = HasCoverImage.local(url)) # whatever the site: nothing's fetched
      expires_in 1.year, public: true
      send_data hit[:io].read, type: hit[:content_type], disposition: "inline", filename: hit[:filename]
    elsif !self.class.proxied?(url)
      head :bad_request
    elsif Isfdb::ImageBackups.isfdb?(url)
      expires_in 1.hour
      send_data PENDING, type: "image/svg+xml", disposition: "inline"
    else
      CoverCacheFetchJob.enqueue(url)
      redirect_to url, allow_other_host: true
    end
  end
end
