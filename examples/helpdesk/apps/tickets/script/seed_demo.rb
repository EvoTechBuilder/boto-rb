# frozen_string_literal: true

# Boots tickets (BOTO_ENV, development by default) and seeds the demo accounts; bin/setup runs it after the migrations.
require "boto"

SOLUTION_ROOT = File.expand_path("../../..", __dir__)
BOOT = Boto::Boot.new(Boto::Botofile.load(File.join(SOLUTION_ROOT, "Botofile")), root: SOLUTION_ROOT)
APP = BOOT.app("tickets", env_name: ENV.fetch("BOTO_ENV", "development"))

result = Tickets::Demo::Seed.call(env: APP.env)
if result.failure?
  puts "demo accounts skipped: #{result.failure.message}"
else
  puts "demo accounts ready: #{Tickets::Demo::Accounts::CUSTOMER_EMAIL}, #{Tickets::Demo::Accounts::AGENT_EMAIL}"
end
