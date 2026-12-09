# frozen_string_literal: true

# Boots tasks in development and seeds the demo data. bin/setup runs it after the migrations; bin/setup --demo runs it alone.
require "boto"

SOLUTION_ROOT = File.expand_path("../../..", __dir__)
BOOT = Boto::Boot.new(Boto::Botofile.load(File.join(SOLUTION_ROOT, "Botofile")), root: SOLUTION_ROOT)
APP = BOOT.app("tasks", env_name: "development")

result = Tasks::Demo::Seed.call(env: APP.env)
puts(result.failure? ? "demo data skipped: #{result.failure.message}" : "demo data ready: board #{result.value.name}")
