# frozen_string_literal: true

# Production takes the JWT secret from the encrypted credentials (boto credentials edit), never from the env.
Boto::Plugin.configure do |plugin|
  plugin.use :auth, secret: -> { plugin.credentials.fetch(:jwt, :secret) }
end
