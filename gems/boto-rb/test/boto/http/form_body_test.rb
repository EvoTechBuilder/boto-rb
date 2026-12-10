# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "rack/request"
require "stringio"

module Boto
  class FormBodyTest < Minitest::Test
    FORM_TYPE = "application/x-www-form-urlencoded"

    def env_for(input, content_type: FORM_TYPE)
      Rack::MockRequest.env_for("/", method: "POST", input: input, "CONTENT_TYPE" => content_type)
    end

    def test_parses_flat_fields
      assert_equal({ "name" => "Ana", "age" => "30" }, FormBody.parse(env_for("name=Ana&age=30")))
    end

    def test_parses_nested_fields
      assert_equal({ "address" => { "city" => "Recife" } }, FormBody.parse(env_for("address[city]=Recife")))
    end

    def test_parses_bracketed_repeats_as_list
      assert_equal({ "tags" => %w[a b] }, FormBody.parse(env_for("tags[]=a&tags[]=b")))
    end

    def test_empty_body_returns_empty_hash
      assert_equal({}, FormBody.parse(env_for("")))
    end

    def test_reuses_form_hash_with_the_same_input_without_reading_it
      input = UnreadableInput.new
      env = env_for("")
      env["rack.input"] = input
      env["rack.request.form_hash"] = { "name" => "Ana" }
      env["rack.request.form_input"] = input

      assert_equal({ "name" => "Ana" }, FormBody.parse(env))
    end

    def test_reuses_form_read_by_rack_request_post
      env = env_for("name=Ana&tags[]=a")
      Rack::Request.new(env).POST

      assert_equal({ "name" => "Ana", "tags" => ["a"] }, FormBody.parse(env))
    end

    def test_reads_input_when_form_hash_belongs_to_another_input
      env = env_for("name=Ana")
      env["rack.request.form_hash"] = { "name" => "Old" }
      env["rack.request.form_input"] = StringIO.new("name=Old")

      assert_equal({ "name" => "Ana" }, FormBody.parse(env))
    end

    def test_declared_length_above_limit_raises_payload_too_large
      env = env_for("a=1")
      env["CONTENT_LENGTH"] = "2000000"

      assert_raises(Boto::Error::PayloadTooLarge) { FormBody.parse(env, limit: 4) }
    end

    def test_body_above_limit_raises_payload_too_large
      assert_raises(Boto::Error::PayloadTooLarge) { FormBody.parse(env_for("a=1234"), limit: 4) }
    end

    def test_malformed_body_raises_bad_request
      error = assert_raises(Boto::Error::BadRequest) { FormBody.parse(env_for("a[]=1&a[b]=2")) }
      assert_equal "invalid form body", error.detail
    end

    def test_form_content_type_ignores_parameters_and_case
      assert FormBody.form_content_type?("application/x-www-form-urlencoded; charset=UTF-8")
      assert FormBody.form_content_type?("APPLICATION/X-WWW-FORM-URLENCODED")
    end

    def test_other_content_types_are_not_form
      refute FormBody.form_content_type?("application/json")
      refute FormBody.form_content_type?(nil)
    end

    # Fails the test if anything tries to read it.
    class UnreadableInput
      def read(*) = raise("input must not be read")
    end
  end
end
