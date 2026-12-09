# frozen_string_literal: true

module Boto
  class Configuration
    # Raised at boot for a form removed in 1.0 (app.use in a config file, config/environments/<env>.rb). The
    # message says how to fix it, so the boot stops instead of running a half-migrated project.
    class RemovedError < App::BootError; end
  end
end
