# frozen_string_literal: true

require "boto/redis"

# Production takes the JWT secret from the encrypted credentials (boto credentials edit), never from the env. The
# events go through Redis, so every process of the service sees the publications of the others.
Boto::Plugin.configure do |plugin|
  plugin.use :auth, secret: -> { plugin.credentials.fetch(:jwt, :secret) }
  plugin.use :pubsub, store: Boto::Redis::PubSubStore.new(url: lambda {
    plugin.env.fetch("REDIS_URL")
  }, solution: "helpdesk")
end
