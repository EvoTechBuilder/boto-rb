# frozen_string_literal: true

# Plugins of the frontend's server, in the order they run. config/environments/<env>/plugins.rb changes their options
# or removes them.
Boto::Plugin.configure do |plugin|
  # Probes: GET /health/live (always 200) and GET /health/ready (503 while a check fails). No token needed.
  plugin.use :health
  # Browser telemetry: the page's vitals and errors go to POST <base>_boto/rum and are relayed to the management ui.
  plugin.use :telemetry, browser: {}
end
