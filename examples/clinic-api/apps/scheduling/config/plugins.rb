# frozen_string_literal: true

# Plugins of scheduling, in the order they run. Plugins of the endpoint (auth, rate_limit) always run after the
# routing, and the others run in the order of these lines. config/environments/<env>/plugins.rb changes their
# options or removes them. Secrets come from plugin.env (process, .env files) at boot.
Boto::Plugin.configure do |plugin|
  # Probes: GET /health/live (always 200) and GET /health/ready (503 while a check fails). No key needed.
  plugin.use :health
  # The cors plugin takes the origins Array itself (no lambda), so it is read once here at boot.
  plugin.use :cors, origins: plugin.env.fetch("CORS_ORIGINS", "").split(",")
  # Partners send X-API-Key; administrators borrow the :admin strategy with authenticate (a JWT signed with ADMIN_JWT_SECRET).
  plugin.use :auth, strategy: Scheduling::Middlewares::Auth::PartnerKey,
                    strategies: {
                      admin: { strategy: :jwt, algorithms: %w[HS256],
                               secret: -> { plugin.env.fetch("ADMIN_JWT_SECRET") } }
                    }
  # One limit per partner (the principal set by :auth); requests without a partner count by client IP.
  plugin.use :rate_limit, limit: 300, period: 60, key: Scheduling::Middlewares::RateLimit::ClientKey.new
end
