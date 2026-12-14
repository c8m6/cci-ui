# frozen_string_literal: true

source "https://rubygems.org"
ruby ">= 3.2.0"
gem "importmap-rails", "~> 2.2"
gem "omniauth_openid_connect", "~> 0.8"
gem "omniauth-rails_csrf_protection", "~> 2.0"
gem "pg", "~> 1.7"
gem "propshaft", "~> 1.1"
gem "puma", "~> 8.2"
gem "rails", "~> 8.1.4"
gem "rubyzip", "~> 3.7"
gem "stimulus-rails", "~> 1.3"
gem "turbo-rails", "~> 2.0"
# Rails >= 8.1.4 supports JSON 3 keyword options in ActiveSupport::JSON.decode.
gem "json", ">= 2.9", "< 4"
# Ruby 4 no longer bundles Fiddle with the interpreter; required by runtime dependencies.
gem "fiddle", "~> 1.1"

# Static analysis also runs when building the application image.
group :build do
  gem "rubocop", "~> 1.93", require: false
  gem "rubocop-rake", "~> 0.7", require: false
end

# Security tools are used for development/CI, never loaded by the application.
group :development, :test do
  gem "brakeman", "~> 8.1", require: false
  gem "bundler-audit", "~> 0.9", require: false
end
