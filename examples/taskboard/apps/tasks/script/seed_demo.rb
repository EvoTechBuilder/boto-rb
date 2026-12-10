# frozen_string_literal: true

# Boots tasks (in BOTO_ENV, development by default) and seeds the demo data. bin/setup runs it after the migrations;
# bin/setup --demo runs it alone, and script/smoke runs it in production.
require "boto"

SOLUTION_ROOT = File.expand_path("../../..", __dir__)
BOOT = Boto::Boot.new(Boto::Botofile.load(File.join(SOLUTION_ROOT, "Botofile")), root: SOLUTION_ROOT)
APP = BOOT.app("tasks", env_name: ENV.fetch("BOTO_ENV", "development"))

result = Tasks::Demo::Seed.call(env: APP.env)
puts(result.failure? ? "demo data skipped: #{result.failure.message}" : "demo data ready: board #{result.value.name}")
