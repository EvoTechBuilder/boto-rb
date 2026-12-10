# frozen_string_literal: true

# Tests take the JWT secret from the env that test/test_helper.rb passes to the boot. Every test request comes from
# one IP, so the global limit is raised here: the tests of the login limit use the limit of their own endpoint.
Boto::Plugin.configure do |plugin|
  plugin.use :rate_limit, limit: 100_000, period: 60
end
