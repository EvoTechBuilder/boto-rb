# frozen_string_literal: true

require "boto/redis"

# The events go through Redis in production, so every process of the service sees the publications of the others.
Boto::Plugin.configure do |plugin|
  plugin.use :pubsub, store: Boto::Redis::PubSubStore.new(url: lambda {
    plugin.env.fetch("REDIS_URL")
  }, solution: "kitchen")
end
