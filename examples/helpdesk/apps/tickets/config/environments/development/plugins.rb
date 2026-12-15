# frozen_string_literal: true

Boto::Plugin.configure do |plugin|
  # Development uses the JWT secret of .env.development.local (bin/setup writes it), so no override is needed.
end
