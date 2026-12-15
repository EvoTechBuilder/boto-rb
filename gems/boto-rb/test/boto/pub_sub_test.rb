# frozen_string_literal: true

require "test_helper"
require "json"
require "bigdecimal"
require "date"

module PubSubTestShop
  class Order < Boto::Model
    id false
    timestamps false
    field :code, String
  end
end

module Boto
  class PubSubTest < Minitest::Test
    def test_encode_and_decode_round_trip_a_message
      payload = PubSub.encode(:status, { "ok" => true }, nil)
      message = PubSub.decode("orders", payload)

      assert_equal '{"event":"status","data":{"ok":true}}', payload
      assert_kind_of PubSub::Message, message
      assert_equal "orders", message.channel
      assert_equal :status, message.event
      assert_equal({ "ok" => true }, message.data)
      assert_nil message.id
    end

    def test_encode_writes_symbol_keys_as_strings
      message = PubSub.decode("orders", PubSub.encode(:status, { ok: [1, "x", nil] }, nil))

      assert_equal({ "ok" => [1, "x", nil] }, message.data)
    end

    def test_id_integer_and_string_survive_the_round_trip
      assert_equal 7, PubSub.decode("c", PubSub.encode(:e, 1, 7)).id
      assert_equal "abc", PubSub.decode("c", PubSub.encode(:e, 1, "abc")).id
    end

    def test_nil_id_is_left_out_of_the_json
      refute_includes PubSub.encode(:e, 1, nil), "\"id\""
    end

    def test_model_is_encoded_as_its_hash_of_attributes
      order = PubSubTestShop::Order.new(code: "A1")

      message = PubSub.decode("orders", PubSub.encode(:created, order, nil))

      assert_equal({ "code" => "A1" }, message.data)
    end

    def test_object_that_json_cannot_hold_raises_argument_error
      assert_raises(ArgumentError) { PubSub.encode(:e, Object.new, nil) }
    end

    def test_time_date_and_decimal_are_written_as_the_schemas_write_them
      data = { at: Time.utc(2026, 1, 1, 10), on: Date.new(2026, 1, 2), price: BigDecimal("12.50") }

      message = PubSub.decode("c", PubSub.encode(:e, data, nil))

      assert_equal({ "at" => "2026-01-01T10:00:00.000Z", "on" => "2026-01-02", "price" => "12.5" }, message.data)
    end

    def test_nested_models_are_converted_too
      orders = [PubSubTestShop::Order.new(code: "A1"), PubSubTestShop::Order.new(code: "B2")]

      message = PubSub.decode("c", PubSub.encode(:e, { orders: orders }, nil))

      assert_equal({ "orders" => [{ "code" => "A1" }, { "code" => "B2" }] }, message.data)
    end

    def test_infinite_decimal_is_refused
      assert_raises(ArgumentError) { PubSub.encode(:e, BigDecimal("Infinity"), nil) }
    end

    def test_nan_is_refused
      assert_raises(ArgumentError) { PubSub.encode(:e, Float::NAN, nil) }
    end

    def test_encode_refuses_an_invalid_id
      assert_raises(ArgumentError) { PubSub.encode(:e, 1, "a\nb") }
    end

    def test_valid_id_accepts_nil_and_integers
      assert PubSub.valid_id?(nil)
      assert PubSub.valid_id?(42)
    end

    def test_valid_id_refuses_line_breaks_and_nul
      refute PubSub.valid_id?("a\rb")
      refute PubSub.valid_id?("a\nb")
      refute PubSub.valid_id?("a\0b")
    end

    def test_valid_id_limits_the_size_in_bytes
      assert PubSub.valid_id?("x" * PubSub::MAX_ID_BYTES)
      refute PubSub.valid_id?("x" * (PubSub::MAX_ID_BYTES + 1))
      assert PubSub.valid_id?("é" * (PubSub::MAX_ID_BYTES / 2))
      refute PubSub.valid_id?("é" * ((PubSub::MAX_ID_BYTES / 2) + 1))
    end

    def test_valid_id_refuses_other_types
      refute PubSub.valid_id?(1.5)
      refute PubSub.valid_id?(:sym)
    end

    def test_not_configured_answers_503_with_the_public_detail_only
      error = PubSub::NotConfigured.new("redis at 10.0.0.9 refused")

      status, _headers, body = error.to_response
      document = JSON.parse(body.first)

      assert_equal 503, status
      assert_equal 503, error.status
      assert_equal PubSub::PUBLIC_DETAIL, document["detail"]
      refute_includes body.first, "10.0.0.9"
      assert_includes error.message, "10.0.0.9"
    end

    def test_unavailable_answers_503_with_the_public_detail_only
      error = PubSub::Unavailable.new("draining")

      status, _headers, body = error.to_response

      assert_equal 503, status
      assert_equal PubSub::PUBLIC_DETAIL, JSON.parse(body.first)["detail"]
      refute_includes body.first, "draining"
    end

    def test_both_errors_are_boto_errors
      assert_operator PubSub::NotConfigured, :<, Boto::Error
      assert_operator PubSub::Unavailable, :<, Boto::Error
    end

    def test_transaction_error_is_declared_as_standard_error
      assert_operator PubSub::TransactionError, :<, StandardError
    end
  end
end
