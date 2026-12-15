# frozen_string_literal: true

Boto::Plugin.configure do |plugin|
  # Development uses the same partner keys and admin secret as production: bin/setup writes ADMIN_JWT_SECRET and the
  # demo data, so no environment override is needed.
end
