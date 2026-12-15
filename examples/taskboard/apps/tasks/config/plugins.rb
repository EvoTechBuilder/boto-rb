# frozen_string_literal: true

# Plugins of tasks, in the order they run. Plugins of the endpoint (auth, rate_limit) always run after the
# routing, and the others run in the order of these lines. config/environments/<env>/plugins.rb changes their
# options or removes them. Secrets come from plugin.env (process, .env files) at boot.
Boto::Plugin.configure do |plugin|
  # Probes: GET /health/live (always 200) and GET /health/ready (503 while a check fails). No token needed.
  plugin.use :health
  # The cors plugin takes the origins Array itself (no lambda), so it is read once here at boot.
  plugin.use :cors, origins: plugin.env.fetch("CORS_ORIGINS", "").split(",")
  # The token is signed with JWT_SECRET (process or .env file); the principal is the verified claims,
  # with sub = account id.
  plugin.use :auth, strategy: :jwt, algorithms: %w[HS256], secret: -> { plugin.env.fetch("JWT_SECRET") }
  plugin.use :rate_limit, limit: 300, period: 60
  # In memory, shared by the solution in one process. Several processes need the Redis store (boto-rb-redis) here.
  plugin.use :pubsub
end
