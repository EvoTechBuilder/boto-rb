# frozen_string_literal: true

# Test requests must send HTTP_HOST: example.org (Rack::MockRequest does not set it), so that host is allowed here.
Boto::Plugin.configure do |plugin|
  plugin.use :hosts, allow: %w[example.org]
end
