# frozen_string_literal: true

require "test_helper"
require "support/app_helpers"

module FormBodyShop
  class Address < Boto::Schema
    field :city, String
  end

  class Input < Boto::Schema
    field :count, Integer
    field :active, Boto::Boolean, required: false
    field :price, BigDecimal
    field :tags, [String], required: false
    field :address, Address, required: false
  end

  class Attachment < Boto::Schema
    field :image, Boto::FormFile, max: 1024, types: %w[image/png]
  end

  class Create < Boto::Endpoint
    post "/inputs"
    body Input, form: true

    def call(body:)
      { count: body.count, active: body.active, price: body.price.to_s("F"), tags: body.tags,
        city: body.address&.city }
    end
  end

  class Plain < Boto::Endpoint
    post "/plain"
    body Input

    def call(body:) = { count: body.count }
  end
end

module Boto
  class EndpointFormBodyTest < Minitest::Test
    include AppHelpers

    FORM_TYPE = "application/x-www-form-urlencoded"
    VALID_FORM = "count=12&active=true&price=9.90&tags[]=a&tags[]=b&address[city]=Recife"

    def post_form(path, input, **headers)
      request_for(namespace: FormBodyShop).post(path, input: input, "CONTENT_TYPE" => FORM_TYPE, **headers)
    end

    def test_form_fields_are_converted_through_the_schema
      res = post_form("/inputs", VALID_FORM)

      assert_equal 200, res.status
      assert_equal({ "count" => 12, "active" => true, "price" => "9.9", "tags" => %w[a b], "city" => "Recife" },
                   json(res.body))
    end

    def test_invalid_field_answers_422_with_its_name
      res = post_form("/inputs", "count=abc&price=1&active=true")

      assert_equal 422, res.status
      assert_includes json(res.body)["errors"], { "param" => "count", "message" => "must be an Integer" }
    end

    def test_undeclared_field_is_discarded
      res = post_form("/inputs", "authenticity_token=x&count=1&price=2&active=false")

      assert_equal 200, res.status
      assert_equal 1, json(res.body)["count"]
    end

    def test_json_still_works_on_a_form_endpoint
      res = post_json("/inputs", { count: 3, price: "1.5", active: true }, namespace: FormBodyShop)

      assert_equal 200, res.status
      assert_equal 3, json(res.body)["count"]
    end

    def test_form_without_the_option_is_not_read
      res = post_form("/plain", "count=1&price=2")

      assert_equal 422, res.status
    end

    def test_declared_length_above_the_limit_answers_413
      res = post_form("/inputs", VALID_FORM, "CONTENT_LENGTH" => "2000000")

      assert_equal 413, res.status
    end

    def test_malformed_form_answers_400
      res = post_form("/inputs", "tags[]=1&tags[b]=2")

      assert_equal 400, res.status
    end

    def test_form_true_with_form_file_is_refused
      error = assert_raises(ArgumentError) do
        Class.new(Boto::Endpoint) do
          post "/upload"
          body FormBodyShop::Attachment, form: true
        end
      end

      assert_equal Boto::Endpoint::FORM_FILE_MESSAGE, error.message
    end

    def test_form_option_must_be_boolean
      error = assert_raises(ArgumentError) do
        Class.new(Boto::Endpoint) do
          post "/inputs"
          body FormBodyShop::Input, form: :sim
        end
      end

      assert_equal Boto::Endpoint::FORM_OPTION_MESSAGE, error.message
    end

    def test_form_body_is_false_by_default
      refute_predicate FormBodyShop::Plain, :form_body?
      assert_predicate FormBodyShop::Create, :form_body?
    end
  end
end
