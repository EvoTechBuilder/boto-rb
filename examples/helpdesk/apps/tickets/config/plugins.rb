# frozen_string_literal: true

# Plugins of tickets, in the order they run. The endpoint plugins (auth, rate_limit) always run after the routing.
# config/environments/<env>/plugins.rb changes their options: production reads the JWT secret from the credentials.
Boto::Plugin.configure do |plugin|
  # Probes: GET /health/live (always 200) and GET /health/ready (503 while a check fails). No token needed.
  plugin.use :health
  # The monitoring agent: in development the batches go to the management UI of `boto run` (port 3900).
  plugin.use :telemetry
  # Bearer JWT of the customers and the agents. The secret comes from .env.development.local in development.
  plugin.use :auth, strategy: :jwt, algorithms: %w[HS256], secret: -> { plugin.env.fetch("JWT_SECRET") }
  # One limit per client IP for the whole API; the login has its own limit per email in its endpoint.
  plugin.use :rate_limit, limit: 300, period: 60
  # Pub/sub of the live streams. In memory here: development and test run the solution in one process. Production
  # uses the Redis store (config/environments/production/plugins.rb).
  plugin.use :pubsub
  # Public documentation: the description tells how to get in, with the demo accounts (BOTO_DEMO=1 only).
  plugin.use :openapi, auth: false, title: "Helpdesk tickets API",
                       description: "Customers open tickets and talk to the agents; agents take the queue.\n\n" \
                                    "Sign in with `POST /auth/login`, then send `Authorization: Bearer <token>`. " \
                                    "The refresh token comes in an HttpOnly cookie: `POST /auth/refresh` renews " \
                                    "both tokens and `POST /auth/logout` ends the session.\n\n" \
                                    "Demo customer: `customer@helpdesk.example` / `demo-customer-2026`.\n\n" \
                                    "Demo agent: `agent@helpdesk.example` / `demo-agent-2026`.\n\n" \
                                    "The demo accounts exist only with BOTO_DEMO=1; `GET /demo` lists them."
  plugin.use :swagger_ui
end
