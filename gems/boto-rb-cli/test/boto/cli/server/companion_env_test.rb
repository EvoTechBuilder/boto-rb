# frozen_string_literal: true

require "test_helper"

module Boto
  module CLI
    class Server
      class CompanionEnvTest < Minitest::Test
        def test_the_management_port_becomes_the_management_url_on_the_announced_host
          assert_equal({ "BOTO_MANAGEMENT_URL" => "http://127.0.0.1:3900" },
                       CompanionEnv.variables({ management_ui: 3900 }, "127.0.0.1"))
        end

        def test_no_management_companion_adds_no_variable
          assert_empty CompanionEnv.variables({}, "127.0.0.1")
          assert_empty CompanionEnv.variables({ other: 4000 }, "127.0.0.1")
        end
      end
    end
  end
end
