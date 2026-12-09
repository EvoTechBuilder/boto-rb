# frozen_string_literal: true

# Production reads its secrets from plugin.env in config/plugins.rb. Per-environment overrides go here, e.g.:
Boto::Plugin.configure do |plugin|
  # plugin.use :hosts, allow: -> { plugin.env.fetch("ALLOWED_HOSTS").split(",") }
end
