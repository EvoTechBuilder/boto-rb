# frozen_string_literal: true

# Test requests must send HTTP_HOST: example.org (Rack::MockRequest does not set it), so that host is allowed here.
# Every test request comes from one IP, so the global limit is raised: the login keeps its own limit per email.
Boto::Plugin.configure do |plugin|
  plugin.use :hosts, allow: %w[example.org]
  plugin.use :rate_limit, limit: 100_000, period: 60
end
