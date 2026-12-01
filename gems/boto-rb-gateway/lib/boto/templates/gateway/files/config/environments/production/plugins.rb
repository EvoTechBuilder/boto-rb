# frozen_string_literal: true

# Production plugins of the gateway. The monitor panel (/_boto) is guarded by this :auth, so the gateway refuses to
# boot without it. PANEL_USERS lists user:password pairs, separated by commas, e.g. PANEL_USERS=ana:secret1,bob:secret2.
# BOTO_MONITOR_TOKEN must be set too: the agents send it with each batch, and the gateway refuses to boot without it.
Boto::Plugin.configure do |plugin|
  plugin.use :auth, strategy: :basic,
                    credentials: -> { plugin.env.fetch("PANEL_USERS").split(",").to_h { _1.split(":", 2) } }
end
