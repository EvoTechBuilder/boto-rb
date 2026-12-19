# frozen_string_literal: true

require "minitest/autorun"
require "rack/mock"
require "boto"

SOLUTION_ROOT = File.expand_path("../../..", __dir__)
# The gateway boots its HTTP refs, and a web ref's :sessions needs BOTO_SECRET_KEY outside development.
# This fixed test secret keeps the tests off the real ENV.
TEST_ENV = { "BOTO_SECRET_KEY" => "test-secret-for-gateway-tests-only-0123456789abcdef" }.freeze
BOOT = Boto::Boot.new(Boto::Botofile.load(File.join(SOLUTION_ROOT, "Botofile")), root: SOLUTION_ROOT, env: TEST_ENV)
APP = BOOT.app("gateway", env_name: "test")
