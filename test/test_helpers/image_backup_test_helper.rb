require "rubygems/package"

# ISFDB image backups in a directory of the test's own, and a stand-in for
# the Google Drive they come from.
module ImageBackupTestHelper
  JPEG = "\xFF\xD8\xFFjpeg".b

  def with_image_backups
    was = ENV["ISFDB_IMAGES_DIR"]
    Dir.mktmpdir do |dir|
      ENV["ISFDB_IMAGES_DIR"] = dir
      yield dir
    end
  ensure
    ENV["ISFDB_IMAGES_DIR"] = was
  end

  # A tar as ISFDB makes them: { "5/50/DMDG1995.jpg" => bytes }
  def image_tar(images)
    io = StringIO.new("".b)
    Gem::Package::TarWriter.new(io) do |tar|
      images.each { |key, bytes| tar.add_file_simple("var/www/html/wiki/images/#{key}", 0o644, bytes.bytesize) { |f| f.write(bytes) } }
    end
    io.string
  end

  def install_images(part, images, modified: Time.utc(2026, 11, 4))
    path = File.join(ENV.fetch("ISFDB_IMAGES_DIR"), "#{part}.part")
    tar = image_tar(images)
    File.binwrite(path, tar)
    Isfdb::ImageBackups.install(part, path, id: "file-#{part}", size: tar.bytesize, modified:)
  end

  def stub_drive_file(id, name, bytes, modified: Time.utc(2026, 11, 4))
    headers = { "Content-Disposition" => %(attachment; filename="#{name}"), "Last-Modified" => modified.httpdate, "Content-Type" => "application/octet-stream" }
    url = Isfdb::ImageBackupSync::DOWNLOAD + id
    stub_request(:get, url).to_return(status: 200, body: bytes, headers:)
    stub_request(:get, url).with(headers: { "Range" => "bytes=0-0" })
                           .to_return(status: 206, body: bytes[0, 1], headers: headers.merge("Content-Range" => "bytes 0-0/#{bytes.bytesize}"))
  end

  def stub_backups_page(*folders)
    links = folders.map { |id| %(<a href="https://drive.google.com/drive/u/4/folders/#{id}">Backups</a>) }.join
    stub_request(:get, Isfdb::ImageBackupSync::BACKUPS_PAGE).to_return(status: 200, body: "<html>#{links}</html>")
  end

  def stub_drive_folder(id, files)
    entries = files.map { |file, name| %(<div class="flip-entry" id="entry-#{file}" tabindex="0"><div class="flip-entry-title">#{name}</div></div>) }.join
    stub_request(:get, Isfdb::ImageBackupSync::FOLDER_VIEW + id).to_return(status: 200, body: entries)
  end
end
