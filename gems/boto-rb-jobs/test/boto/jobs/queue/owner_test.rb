# frozen_string_literal: true

require "test_helper"

module Boto
  module Jobs
    class Queue
      class OwnerTest < Minitest::Test
        def test_a_token_names_the_host_and_the_process_and_stays_in_the_owner_column
          token = Owner.token(host: "h" * 100, pid: 4242)

          assert_operator token.length, :<=, 64
          host = "h" * Owner::HOST_LIMIT

          assert_equal "#{host}:4242", Owner.process(token)
        end

        def test_a_token_of_another_format_has_no_process
          assert_nil Owner.process("3f1c2a9e-0000-4000-8000-000000000000")
          assert_nil Owner.process(nil)
        end

        def test_the_panel_never_gets_the_random_part
          token = Owner.token(host: "box", pid: 7)

          assert_equal "box:7", Owner.process(token)
          refute_includes Owner.process(token), token.split(":").last
        end
      end
    end
  end
end
