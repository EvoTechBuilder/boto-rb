# frozen_string_literal: true

# Plugins for gateway, in the order they run: the gateway serves each referenced HTTP service under its own prefix.
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :gateway
end
