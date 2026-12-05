# frozen_string_literal: true

# Plugins of shop, in the order they run. The sessions key comes from BOTO_SECRET_KEY outside development.
# hosts needs ALLOWED_HOSTS outside development (a comma list); config/environments/<env>/plugins.rb changes them.
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :hosts, allow: plugin.env.fetch("ALLOWED_HOSTS", "").split(",").reject(&:empty?)
  plugin.use :secure_headers
  plugin.use :sessions
  plugin.use :csrf
  # The orders page follows a channel, and the operations publish on it.
  plugin.use :pubsub
end
