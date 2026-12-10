# frozen_string_literal: true

# Development uses the JWT secret of .env.development.local (bin/setup writes it), so no override is needed.
Boto::Plugin.configure do |plugin|
end
