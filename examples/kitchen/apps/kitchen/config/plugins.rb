# frozen_string_literal: true

# Plugins of kitchen, in the order they run. The sessions key comes from BOTO_SECRET_KEY outside development.
# hosts needs ALLOWED_HOSTS outside development (a comma list); config/environments/<env>/plugins.rb changes them.
Boto::Plugin.configure do |plugin|
  plugin.use :health
  # The monitoring agent: in development the batches go to the management UI of `boto run` (port 3900).
  plugin.use :telemetry
  plugin.use :hosts, allow: plugin.env.fetch("ALLOWED_HOSTS", "").split(",").reject(&:empty?)
  plugin.use :secure_headers
  plugin.use :sessions
  plugin.use :csrf
  # In-memory: one process only. config/environments/production/plugins.rb swaps it for the Redis store
  # (boto-rb-redis), so every worker sees the events.
  plugin.use :pubsub
  # The session's user; the endpoints that serve the login and the demo skip it.
  plugin.use :auth, strategy: Kitchen::Middlewares::Auth::SessionUser
  # Per client IP; the login adds its own limit per email.
  plugin.use :rate_limit, limit: 300, period: 60
end
