# Nightly: any new ISFDB image backups, into the store covers are read from
# (docs/CATALOG.md, "Cover proxy"). Most nights it only looks.
class IsfdbImageBackupJob < ApplicationJob
  queue_as :default

  def perform = Isfdb::ImageBackupSync.run
end
