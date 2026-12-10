# frozen_string_literal: true

# Boots kitchen for its database, then seeds the menu and (with BOTO_DEMO=1 in the project env) the demo accounts.
require "boto"

root = File.expand_path("../../..", __dir__)
boot = Boto::Boot.new(Boto::Botofile.load(File.join(root, "Botofile")), root:)
app = boot.app("kitchen", env_name: "development")
result = Kitchen::Demo::Seed.call(env: app.env)
abort("seed failed: #{result.failure.message}") if result.failure?
