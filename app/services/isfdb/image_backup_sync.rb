require "net/http"

module Isfdb
  # Brings ISFDB's image backups in when there are new ones
  # (Isfdb::ImageBackups holds and reads them). Each night it asks Google
  # Drive for every file's name, size and date — nothing is downloaded —
  # and fetches only the files that differ from the ones held.
  #
  # Which files: those in the folders ISFDB's backups blog page links to
  # (three of them, added when Mark asked, 2026-12-28; the database backups
  # are found the same way by isfdb-adapter), else the ids in
  # config/isfdb_image_backups.yml. The names carry no date, so where a part
  # is there twice, the one Drive says was modified last.
  #
  # A full set is ~18 GB and takes ~12 minutes a file, more than one night's
  # app window, so a run stops starting files after START_FOR and the next
  # night carries on; each finished file is in use straight away.
  class ImageBackupSync
    class Error < StandardError; end

    BACKUPS_PAGE = "https://isfdb.blogspot.com/p/backups.html"
    FOLDER_LINK = %r{drive\.google\.com/drive/(?:u/\d+/)?folders/([\w-]{10,})}
    FOLDER_VIEW = "https://drive.google.com/embeddedfolderview?id="
    DOWNLOAD = "https://drive.usercontent.google.com/download?export=download&confirm=t&id="
    ENTRY = %r{id="entry-([\w-]+)".*?flip-entry-title">([^<]*)<}m
    PART_NAME = /\Aimages-([0-9a-f])(?![0-9a-z]).*\.tar\z/i

    START_FOR = 2.hours + 10.minutes
    STOP_AFTER = 2.hours + 40.minutes # 04:45 for a 02:05 start: inside the app window
    MAX_REDIRECTS = 5
    CHECKED = "last_checked"
    OVERDUE = 3.days

    Remote = Struct.new(:id, :name, :size, :modified, keyword_init: true)

    def self.run(...) = new(...).run

    # Said in the morning digest's channel when the nightly check hasn't
    # managed a run lately — including when it never ran at all.
    def self.warn_if_overdue
      return unless ImageBackups.dir

      at = File.mtime(File.join(ImageBackups.dir, CHECKED)) if File.exist?(File.join(ImageBackups.dir, CHECKED))
      return if at && at > OVERDUE.ago

      Notifications.notify(Notifications::Event.new(kind: :isfdb_images, level: :warn, title: "ISFDB cover backups aren't being checked",
        fields: {}, description: "The last complete check was #{at ? at.to_date.iso8601 : 'never'}. New ISFDB covers stay “Cover pending” until IsfdbImageBackupJob works."))
    end

    # `only:` some parts ("5"), for a trial.
    def initialize(only: nil, files: YAML.load_file(Rails.root.join("config/isfdb_image_backups.yml")))
      @files = files
      @only = only
    end

    # -> the parts brought in. Raises at the end if anything went wrong, so
    # the job fails where failures are watched, with the rest already done.
    def run
      @started = Time.current
      @problems = []
      FileUtils.mkdir_p(ImageBackups.dir)
      Dir.glob(File.join(ImageBackups.dir, "*.part")).each { |f| File.delete(f) } # an interrupted run's

      files = @files.merge(attempt("ISFDB's backups page") { linked_files } || {})
      files = files.slice(*@only) if @only
      due = files.sort.filter_map do |part, ids|
        remote = attempt("images-#{part}.tar") { Array(ids).map { |id| look(id, part) }.max_by(&:modified) } or next
        [ part, remote ] unless held?(part, remote)
      end
      done, waiting = [], due.map(&:first)
      due.each do |part, remote|
        break if Time.current - @started > START_FOR

        waiting.delete(part)
        attempt("images-#{part}.tar") { done << part if bring_in(part, remote) }
      end
      announce(done, waiting) if done.any?
      raise Error, @problems.join("; ") if @problems.any?

      FileUtils.touch(File.join(ImageBackups.dir, CHECKED))
      done
    end

    private

    def attempt(what)
      yield
    rescue StandardError => e
      Rails.logger.error("ISFDB image backups: #{what}: #{e.class}: #{e.message}")
      @problems << "#{what}: #{e.message}"
      nil
    end

    # { "5" => [file ids] } from the folders of images the page links to,
    # directly or one folder down; {} when there are none.
    def linked_files
      get(BACKUPS_PAGE).scan(FOLDER_LINK).flatten.uniq.flat_map { |id| images_in(id) }
                       .group_by { |_, name| name[PART_NAME, 1].downcase }
                       .transform_values { |entries| entries.map(&:first).uniq }
    end

    def images_in(folder, depth: 1)
      entries = get(FOLDER_VIEW + folder).scan(ENTRY).map { |id, name| [ id, CGI.unescapeHTML(name).strip ] }
      inside = depth.zero? ? [] : entries.select { |_, name| name.match?(/image/i) && !name.match?(/\.\w+\z/) }
      entries.select { |_, name| name.match?(PART_NAME) } + inside.flat_map { |id, _| images_in(id, depth: depth - 1) }
    end

    def look(id, part)
      request(DOWNLOAD + id, "Range" => "bytes=0-0") do |response|
        name = response["content-disposition"].to_s[/filename="([^"]+)"/, 1]
        # Google answers with a web page when it won't hand the file over
        # (too many downloads, no longer shared).
        raise Error, "Google Drive didn't offer the file (#{response.content_type})" unless name
        raise Error, "Drive file #{id} is #{name}" unless name[PART_NAME, 1]&.downcase == part

        Remote.new(id:, name:, size: response["content-range"].to_s[%r{/(\d+)\z}, 1].to_i, modified: Time.httpdate(response["last-modified"]))
      end
    end

    def held?(part, remote)
      held = ImageBackups.part(part)
      held && held.size == remote.size && held.modified == remote.modified.to_i
    end

    def bring_in(part, remote)
      path = File.join(ImageBackups.dir, "#{part}.part")
      request(DOWNLOAD + remote.id) do |response|
        File.open(path, "wb") do |file|
          response.read_body do |chunk|
            raise Error, "stopped, too slow to finish tonight" if Time.current - @started > STOP_AFTER

            file.write(chunk)
          end
        end
      end
      raise Error, "got #{File.size(path)} bytes of #{remote.size}" unless File.size(path) == remote.size

      ImageBackups.install(part, path, id: remote.id, size: remote.size, modified: remote.modified)
    ensure
      File.delete(path) if path && File.exist?(path)
    end

    def announce(done, waiting)
      images = done.sum { |part| ImageBackups.part(part).images }
      rest = "The other #{waiting.size} files follow over the next nights." if waiting.any?
      Notifications.notify(Notifications::Event.new(kind: :isfdb_images, level: :info, title: "New ISFDB cover backups",
        fields: {}, description: [ "#{done.size} of 16 files brought in (#{images} images).", rest ].compact.join(" ")))
    end

    def get(url)
      request(url) { |response| response.body.dup.force_encoding("UTF-8").scrub }
    end

    def request(url, headers = {}, &block)
      uri = URI.parse(url)
      MAX_REDIRECTS.succ.times do
        result = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 15, read_timeout: 60) do |http|
          http.request(Net::HTTP::Get.new(uri, headers)) do |response|
            case response
            when Net::HTTPSuccess then return block.call(response)
            when Net::HTTPRedirection then next
            else raise Error, "HTTP #{response.code} from #{uri.host}"
            end
          end
        end
        uri = URI.join(uri, result["location"])
      end
      raise Error, "too many redirects from #{uri.host}"
    end
  end
end
