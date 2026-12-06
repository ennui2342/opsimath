source "https://rubygems.org"

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 8.1.3"
# The modern asset pipeline for Rails [https://github.com/rails/propshaft]
gem "propshaft"
# Use postgresql as the database for Active Record
gem "pg", "~> 1.1"
# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"
# Use JavaScript with ESM import maps [https://github.com/rails/importmap-rails]
gem "importmap-rails"
# Hotwire's SPA-like page accelerator [https://turbo.hotwired.dev]
gem "turbo-rails"
# Hotwire's modest JavaScript framework [https://stimulus.hotwired.dev]
gem "stimulus-rails"
# Use Tailwind CSS [https://github.com/rails/tailwindcss-rails]
gem "tailwindcss-rails"
# Encapsulated, testable view components + a Storybook-like Preview
# catalog — the design-system foundation, see docs/UI_PRINCIPLES.md
gem "view_component"
# Build JSON APIs with ease [https://github.com/rails/jbuilder]
gem "jbuilder"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
gem "bcrypt", "~> 3.1.7"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[ windows jruby ]

# Use the database-backed adapters for Rails.cache, Active Job, and Action Cable
gem "solid_cache"
gem "solid_queue"
gem "solid_cable"

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

# Add HTTP asset caching/compression and X-Sendfile acceleration to Puma [https://github.com/basecamp/thruster/]
gem "thruster", require: false

# Use Active Storage variants [https://guides.rubyonrails.org/active_storage_overview.html#transforming-images]
gem "image_processing", "~> 2.0", ">= 2.0.3"
# image_processing 2.x no longer pulls in its backend; Active Storage variants use vips.
# Loaded on demand (as 1.x did), so booting the app needs no libvips (CI's scan_js runner has none).
gem "ruby-vips", "~> 2.2", require: false

# Model versioning/audit history [https://github.com/paper-trail-gem/paper_trail]
# — see docs/PHILOSOPHY.md principle 15
gem "paper_trail"

# No longer a default gem as of Ruby 3.4 — needed for the Goodreads CSV import
gem "csv"

# Reviews are stored as Markdown (docs/DATA_MODEL.md): reverse_markdown
# converts Goodreads' HTML on ingestion, kramdown renders it back to HTML
# for display — kramdown is also Jekyll's parser, so scifipraxis renders
# the same stored text identically.
gem "reverse_markdown", "~> 3.1"
gem "kramdown", "~> 2.6"
gem "kramdown-parser-gfm", "~> 1.1" # GFM input, matching Jekyll's default

# Postgres is the app database; sqlite3 is only used to build the
# read-only mobile snapshot (docs/MOBILE.md). Vendors its own libsqlite3,
# so no system dependency beyond a compiler.
gem "sqlite3", "~> 2.7"

group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"

  # Audits gems for known security defects (use config/bundler-audit.yml to ignore issues)
  gem "bundler-audit", require: false

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem "brakeman", require: false

  # Omakase Ruby styling [https://github.com/rails/rubocop-rails-omakase/]
  gem "rubocop-rails-omakase", require: false
end

group :development do
  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem "web-console"
end

group :test do
  # Use system testing [https://guides.rubyonrails.org/testing.html#system-testing]
  gem "capybara"
  gem "selenium-webdriver"

  # Stubs HTTP requests to isfdb-adapter in tests rather than hitting the
  # real network — see Isfdb::Client
  gem "webmock"
end
