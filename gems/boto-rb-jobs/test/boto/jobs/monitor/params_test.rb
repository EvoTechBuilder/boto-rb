# frozen_string_literal: true

require "test_helper"
require "json"

module Boto
  module Jobs
    class Monitor
      class ParamsTest < Minitest::Test
        # Stands in for the telemetry filter: any name with "password" or "token" is sensitive.
        class Mask
          def filtered?(name) = name.include?("password") || name.include?("token")
        end

        def params = Params.new(Mask.new)

        def json(value) = JSON.generate(value)

        def test_a_sensitive_value_is_masked_whatever_its_type
          shown = params.call(json("password" => "s3cret", "count" => 3, "user_token" => nil))

          assert_equal({ "password" => Params::MASK, "count" => 3, "user_token" => Params::MASK }, shown)
        end

        def test_a_sensitive_name_inside_a_nested_hash_is_masked
          shown = params.call(json("order" => { "id" => 9, "api_token" => "abc" }))

          assert_equal({ "order" => { "id" => 9, "api_token" => Params::MASK } }, shown)
        end

        def test_text_is_cut_at_the_limit
          shown = params.call(json("note" => "x" * 500))

          assert_equal Params::TEXT_LIMIT, shown["note"].length
        end

        def test_a_list_keeps_its_first_items_only
          shown = params.call(json("ids" => (1..50).to_a))

          assert_equal (1..Params::LIST_LIMIT).to_a, shown["ids"]
        end

        def test_text_that_is_not_a_json_object_shows_no_params
          assert_equal({}, params.call("not json"))
          assert_equal({}, params.call(json([1, 2])))
          assert_equal({}, params.call(nil))
        end

        def test_a_sensitive_value_never_reaches_the_output
          shown = params.call(json("password" => "hunter2", "other" => { "password" => ["hunter2"] }))

          refute_includes JSON.generate(shown), "hunter2"
        end
      end
    end
  end
end
