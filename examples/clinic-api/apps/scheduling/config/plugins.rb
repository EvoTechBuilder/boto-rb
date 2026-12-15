# frozen_string_literal: true

# Plugins of scheduling, in the order they run. Plugins of the endpoint (auth, rate_limit) always run after the
# routing, and the others run in the order of these lines. config/environments/<env>/plugins.rb changes their
# options or removes them. Secrets come from plugin.env (process, .env files) at boot.
Boto::Plugin.configure do |plugin|
  # Probes: GET /health/live (always 200) and GET /health/ready (503 while a check fails). No key needed.
  plugin.use :health
  # The monitoring agent: in development the batches go to the management UI of `boto run` (port 3900).
  plugin.use :telemetry
  # The cors plugin takes the origins Array itself (no lambda), so it is read once here at boot.
  plugin.use :cors, origins: plugin.env.fetch("CORS_ORIGINS", "").split(",")
  # Partners send X-API-Key; administrators borrow the :admin strategy with authenticate
  # (a JWT signed with ADMIN_JWT_SECRET).
  plugin.use :auth, strategy: Scheduling::Middlewares::Auth::PartnerKey,
                    strategies: {
                      admin: { strategy: :jwt, algorithms: %w[HS256],
                               secret: -> { plugin.env.fetch("ADMIN_JWT_SECRET") } }
                    }
  # One limit per partner (the principal set by :auth); requests without a partner count by client IP.
  plugin.use :rate_limit, limit: 300, period: 60, key: Scheduling::Middlewares::RateLimit::ClientKey.new
  # Public documentation: the description tells how to get in, with the demo accounts (BOTO_DEMO=1 only).
  plugin.use :openapi, auth: false, title: "Clinic scheduling API",
                       description: "Scheduling of the clinic's doctors and appointments.\n\n" \
                                    "Partners: send the header `X-API-Key: demo-partner-key-2026` " \
                                    "(a demo key, only with BOTO_DEMO=1).\n\n" \
                                    "Administrators: `POST /admin/sessions` with the demo login " \
                                    "`admin@clinic.example` and password `demo-password-2026`, then send " \
                                    "`Authorization: Bearer <token>` in the next requests."
  plugin.use :swagger_ui
  plugin.use :scalar
end
