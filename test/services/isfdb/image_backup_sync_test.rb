require "test_helper"

module Isfdb
  class ImageBackupSyncTest < ActiveJob::TestCase
    include JobTestHelper
    include ImageBackupTestHelper

    URL = "https://www.isfdb.org/wiki/images/5/50/DMDG1995.jpg"

    test "the nightly job: new files brought in, then only looked at until they change" do
      with_image_backups do |dir|
        stub_backups_page
        ids = YAML.load_file(Rails.root.join("config/isfdb_image_backups.yml"))
        assert_equal ImageBackups::PARTS, ids.keys
        ids.each { |part, id| stub_drive_file(id, "images-#{part}.tar", image_tar("#{part}/#{part}0/A.jpg" => ImageBackupTestHelper::JPEG)) }
        stub_drive_file(ids["5"], "images-5.tar", image_tar("5/50/DMDG1995.jpg" => ImageBackupTestHelper::JPEG))

        events = capturing_notifications { assert_equal ImageBackups::PARTS, IsfdbImageBackupJob.perform_now }
        assert_match(/16 of 16 files brought in \(16 images\)/, events.sole.description)
        assert_equal ImageBackupTestHelper::JPEG, ImageBackups.read(URL)[:io].read
        assert_empty Dir.glob("#{dir}/*.part")

        assert_empty capturing_notifications { assert_empty IsfdbImageBackupJob.perform_now }

        stub_drive_file(ids["5"], "images-5.tar", image_tar("5/50/DMDG1995.jpg" => ImageBackupTestHelper::JPEG + "2"), modified: Time.utc(2027, 2, 1))
        assert_equal [ "5" ], IsfdbImageBackupJob.perform_now
        assert_equal ImageBackupTestHelper::JPEG + "2", ImageBackups.read(URL)[:io].read
        assert_equal 1, Dir.glob("#{dir}/5-*.tar").size # the old one's gone
      end
    end

    test "folders of images linked from ISFDB's blog take over from the listed files, the newest of each" do
      with_image_backups do
        stub_backups_page("databasefolder", "imagesfolder1", "imagesfolder2")
        stub_drive_folder("databasefolder", "db" => "backup-MySQL-55-2026-12-26.zip")
        stub_drive_folder("imagesfolder1", "old5" => "images-5.tar", "tmp" => "images-tmp.tar")
        stub_drive_folder("imagesfolder2", "new5" => "images-5.tar")
        stub_drive_file("old5", "images-5.tar", image_tar("5/50/OLD.jpg" => ImageBackupTestHelper::JPEG))
        stub_drive_file("new5", "images-5.tar", image_tar("5/50/DMDG1995.jpg" => ImageBackupTestHelper::JPEG), modified: Time.utc(2027, 1, 3))

        assert_equal [ "5" ], ImageBackupSync.run(files: { "5" => "listed5" })
        assert_equal "new5", ImageBackups.part("5").id
      end
    end

    test "a file Drive won't give fails the run, after the others are in" do
      with_image_backups do |dir|
        stub_backups_page
        stub_request(:get, ImageBackupSync::DOWNLOAD + "f1").to_return(status: 200, body: "<html>Quota exceeded", headers: { "Content-Type" => "text/html" })
        stub_drive_file("f5", "images-5.tar", image_tar("5/50/DMDG1995.jpg" => ImageBackupTestHelper::JPEG))

        error = assert_raises(ImageBackupSync::Error) { ImageBackupSync.run(files: { "1" => "f1", "5" => "f5" }) }
        assert_match(/images-1\.tar: Google Drive didn't offer the file/, error.message)
        assert ImageBackups.read(URL)
        assert_not File.exist?(File.join(dir, ImageBackupSync::CHECKED))
      end
    end

    test "a much smaller or cut-off file doesn't replace a good one" do
      with_image_backups do |dir|
        install_images("5", 10.times.to_h { |i| [ "5/50/#{i}.jpg", ImageBackupTestHelper::JPEG ] })
        assert_raises(RuntimeError) { install_images("5", { "5/50/0.jpg" => ImageBackupTestHelper::JPEG }, modified: Time.utc(2027)) }
        assert_equal 10, ImageBackups.part("5").images

        File.binwrite("#{dir}/cut", image_tar("5/50/0.jpg" => "x" * 5000)[0, 2000])
        assert_raises(RuntimeError) { ImageBackups.scan("#{dir}/cut") }
      end
    end

    test "no check for days, or ever, is said in Discord" do
      with_image_backups do |dir|
        assert_match(/never/, capturing_notifications { ImageBackupSync.warn_if_overdue }.sole.description)
        FileUtils.touch("#{dir}/#{ImageBackupSync::CHECKED}")
        assert_empty capturing_notifications { ImageBackupSync.warn_if_overdue }
        FileUtils.touch("#{dir}/#{ImageBackupSync::CHECKED}", mtime: 4.days.ago.to_time)
        assert_equal 1, capturing_notifications { ImageBackupSync.warn_if_overdue }.size
      end
    end

    test "names with escapes and long names are found; other things aren't" do
      with_image_backups do
        long = "#{'L' * 90}.jpg"
        install_images("a", { "a/a1/What?_é.jpg" => ImageBackupTestHelper::JPEG, "a/a2/#{long}" => ImageBackupTestHelper::JPEG })

        assert ImageBackups.read("https://isfdb.org/wiki/images/a/a1/What%3F_%C3%A9.jpg")
        assert ImageBackups.read("https://www.isfdb.org/wiki/images/a/a2/#{long}")
        assert_nil ImageBackups.read("https://www.isfdb.org/wiki/images/a/a1/Other.jpg")
        assert_nil ImageBackups.read("https://www.isfdb.org/wiki/images/b/b1/Other.jpg")
        assert_nil ImageBackups.read("https://covers.openlibrary.org/wiki/images/a/a2/#{long}")
      end
    end
  end
end
