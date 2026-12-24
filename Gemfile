# frozen_string_literal: true

source "https://rubygems.org"

gemspec path: "gems/boto-rb"
gemspec path: "gems/boto-rb-cli"
gemspec path: "gems/boto-rb-security"
gemspec path: "gems/boto-rb-web"
gemspec path: "gems/boto-rb-redis"
gemspec path: "gems/boto-rb-swaggerui"
gemspec path: "gems/boto-rb-data"
gemspec path: "gems/boto-rb-jobs"
gemspec path: "gems/boto-rb-storage"
gemspec path: "gems/boto-rb-storage-s3"
gemspec path: "gems/boto-rb-oauth2"
gemspec path: "gems/boto-rb-oidc"
gemspec path: "gems/boto-rb-gateway"
gemspec path: "gems/boto-rb-management-ui"
gemspec path: "gems/boto-rb-scalar"
gemspec path: "gems/boto-rb-telemetry"

gem "minitest", "~> 6.0"
gem "pg", "~> 1.5"
gem "rake", "~> 13.0"
gem "rubocop", "~> 1.93", require: false
gem "rubocop-minitest", "~> 0.41", require: false
gem "rubocop-performance", "~> 1.27", require: false

# The e2e fixture's shop project (gems/boto-rb-web/test/e2e/fixture) uses the official UI kit and this test-only one; the group is the one boto bundle gives a project.
group :boto_project_shop do
  gem "boto-rb-ui", path: "gems/boto-rb-ui"
  gem "boto-ui-testkit", path: "gems/boto-rb-web/test/support/kits/boto-ui-testkit"
end
