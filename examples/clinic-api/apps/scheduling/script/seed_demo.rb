# frozen_string_literal: true

# Boots scheduling (in BOTO_ENV, development by default) and seeds the demo data.
# bin/setup runs it after the migrations.
require "boto"

SOLUTION_ROOT = File.expand_path("../../..", __dir__)
BOOT = Boto::Boot.new(Boto::Botofile.load(File.join(SOLUTION_ROOT, "Botofile")), root: SOLUTION_ROOT)
APP = BOOT.app("scheduling", env_name: ENV.fetch("BOTO_ENV", "development"))

result = Scheduling::Demo::Seed.call(env: APP.env)
puts(result.failure? ? "demo data skipped: #{result.failure.message}" : "demo data ready: admin #{Scheduling::Demo::Accounts::ADMIN_EMAIL}")
