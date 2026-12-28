module Isfdb
  # ISFDB's cover scans from the image backups it publishes, not from its
  # web server. On 2026-12-24, after a week of bot attacks, ISFDB put
  # Cloudflare's "are you human?" check in front of every page, images
  # included, so opsimath can't (and shouldn't) fetch covers there any
  # more. The backups are 16 tar files on Google Drive, images-0.tar to
  # images-f.tar, ~1.2 GB each: MediaWiki files an upload under the first
  # digits of its name's hash, so /wiki/images/5/50/X.jpg is in images-5.tar.
  #
  # The tars are kept whole on the storage volume, each with an index of
  # where every image starts, and a cover is read straight out of its tar:
  # ~240,000 loose files would swamp the NAS (it stats ~200 a second).
  # An index names its tar and is renamed into place last, so a reader sees
  # the old pair or the new one. Isfdb::ImageBackupSync brings new ones in.
  module ImageBackups
    PARTS = [ *"0".."9", *"a".."f" ].freeze
    HOSTS = %w[www.isfdb.org isfdb.org].freeze
    IMAGE_PATH = %r{\A/wiki/images/(([0-9a-f])/[0-9a-f]{2}/[^/]+)\z}
    BLOCK = 512
    TYPES = { "\xFF\xD8\xFF".b => "image/jpeg", "\x89PNG".b => "image/png", "GIF8".b => "image/gif", "RIFF".b => "image/webp" }.freeze

    # What an index says about its tar: `tar` its file name, the rest what
    # Drive said of the file it came from (ImageBackupSync compares them).
    Part = Struct.new(:tar, :id, :size, :modified, :images)

    module_function

    # ENV["ISFDB_IMAGES_DIR"], else storage/isfdb_images (on the volume web
    # and worker share); none in tests unless set.
    def dir = ENV["ISFDB_IMAGES_DIR"].presence || (Rails.root.join("storage", "isfdb_images").to_s unless Rails.env.test?)

    def isfdb?(url)
      HOSTS.include?(URI.parse(url.to_s).host)
    rescue URI::InvalidURIError
      false
    end

    # -> { io:, filename:, content_type: }, as HasCoverImage.fetch_image
    # gives, or nil when the image isn't in the backups we hold.
    def read(url)
      return unless dir && isfdb?(url)

      key, part = URI.decode_uri_component(URI.parse(url).path).match(IMAGE_PATH)&.captures
      return unless key

      index = File.binread(index_path(part))
      at = index.index("\n#{key}\t".b) or return
      offset, size = index[(at + key.bytesize + 2)...index.index("\n", at + 1)].split("\t").map(&:to_i)
      bytes = File.binread(File.join(dir, header(index).tar), size, offset)
      type = TYPES.find { |magic, _| bytes&.start_with?(magic) }&.last or return
      { io: StringIO.new(bytes), filename: File.basename(key), content_type: type }
    rescue Errno::ENOENT
      nil # not here yet, or replaced between the two reads
    end

    # Changes whenever a part does: "was this looked for in the backups we
    # hold now?" (WishlistCoverGrouping).
    def version = dir && Digest::SHA1.hexdigest(PARTS.map { |name| part(name)&.tar }.to_json)[0, 12]

    def part(name)
      File.open(index_path(name), "rb") { |f| header(f.gets.to_s) }
    rescue Errno::ENOENT
      nil
    end

    # A downloaded tar into service: indexed, checked, then switched to.
    def install(name, path, id:, size:, modified:)
      entries = scan(path).select { |key, _, _| key.start_with?("#{name}/") }
      was = part(name)
      # A cut-off or wrong file must not replace a good one: ISFDB's scans
      # only ever grow, give or take a few deletions.
      raise "images-#{name}.tar has #{entries.size} images#{", the one it replaces #{was.images}" if was}" if entries.empty? || (was && entries.size < was.images * 0.9)

      tar = "#{name}-#{modified.to_i}-#{size}.tar"
      File.rename(path, File.join(dir, tar))
      lines = entries.map { |entry| entry.join("\t".b) }
      File.binwrite("#{index_path(name)}.new", [ [ tar, id, size, modified.to_i, entries.size ].join("\t").b, *lines ].join("\n".b) + "\n")
      File.rename("#{index_path(name)}.new", index_path(name))
      File.delete(File.join(dir, was.tar)) if was && was.tar != tar && File.exist?(File.join(dir, was.tar))
      entries.size
    end

    # [[key, offset, size]] of the images in a tar, by hopping from header
    # to header — the images themselves aren't read.
    def scan(path)
      found = []
      File.open(path, "rb") do |f|
        long_name = nil
        while (head = f.read(BLOCK)) && head.bytesize == BLOCK && head.getbyte(0) != 0
          raise "#{File.basename(path)} isn't a tar file" unless head[257, 5] == "ustar"

          size = head[124, 12].to_i(8)
          start = f.pos
          type = head[156]
          if type == "L" # GNU tar: the next entry's name, too long for its header
            long_name = f.read(size).delete_suffix("\0")
          else
            name = long_name || [ (head[345, 155].unpack1("Z*") if head[257, 6] == "ustar\0"), head[0, 100].unpack1("Z*") ].compact_blank.join("/")
            long_name = nil
            key = name[%r{/images(/[0-9a-f]/[0-9a-f]{2}/[^/\t\n]+)\z}n, 1]
            found << [ key.delete_prefix("/"), start, size ] if key && [ "0", "\0" ].include?(type)
          end
          f.seek(start + (size.fdiv(BLOCK).ceil * BLOCK))
        end
        raise "#{File.basename(path)} is cut short" if head.nil? || f.pos > f.size
      end
      found
    end

    def index_path(name) = File.join(dir, "#{name}.index")

    def header(index)
      tar, id, size, modified, images = index[0...(index.index("\n") || index.size)].split("\t")
      Part.new(tar, id, size.to_i, modified.to_i, images.to_i)
    end
  end
end
