# frozen_string_literal: true

require "test_helper"

class DecoderTest < Minitest::Test
  def decode(type, value, dialect_name: :sqlite)
    Boto::Orm::Decoder.for(type, dialect_name).call(value)
  end

  def test_integer_string_and_text_need_no_decoder_on_sqlite
    %i[integer string text].each { assert_nil Boto::Orm::Decoder.for(it, :sqlite), it.to_s }
  end

  def test_postgres_needs_no_decoder_because_the_type_map_covers_every_type
    Boto::Orm::Decoder::TYPES.each { assert_nil Boto::Orm::Decoder.for(it, :postgres), it.to_s }
  end

  def test_boolean_from_sqlite_integers
    assert_equal true, decode(:boolean, 1)
    assert_equal false, decode(:boolean, 0)
  end

  def test_decimal_keeps_the_digits
    assert_equal BigDecimal("10.50"), decode(:decimal, "10.50")
    assert_equal BigDecimal("3"), decode(:decimal, 3)
    assert_equal BigDecimal("0.1"), decode(:decimal, 0.1)
    assert_kind_of BigDecimal, decode(:decimal, "1")
  end

  def test_float
    assert_in_delta(1.5, decode(:float, "1.5"))
    assert_in_delta(2.0, decode(:float, 2))
  end

  def test_date_from_iso_text
    assert_equal Date.new(2024, 1, 2), decode(:date, "2024-01-02")
  end

  def test_time_without_zone_is_utc_with_microseconds
    read = decode(:time, "2024-01-02 03:04:05.123456")

    assert_equal Time.utc(2024, 1, 2, 3, 4, 5, 123_456), read
    assert_predicate read, :utc?
  end

  def test_time_fraction_is_padded_on_the_right
    assert_equal Time.utc(2024, 1, 2, 3, 4, 5, 500_000), decode(:time, "2024-01-02 03:04:05.5")
  end

  def test_time_accepts_t_without_fraction
    assert_equal Time.utc(2024, 1, 2, 3, 4, 5), decode(:time, "2024-01-02T03:04:05")
  end

  def test_time_with_z_or_offset_is_converted_to_utc
    assert_equal Time.utc(2024, 1, 2, 3, 4, 5), decode(:time, "2024-01-02 03:04:05Z")

    read = decode(:time, "2024-01-02 00:04:05.5-03:00")

    assert_equal Time.utc(2024, 1, 2, 3, 4, 5, 500_000), read
    assert_predicate read, :utc?
  end

  def test_datetime_uses_the_time_decoder
    assert_same Boto::Orm::Decoder.for(:time, :sqlite), Boto::Orm::Decoder.for(:datetime, :sqlite)
  end

  def test_time_rejects_an_unknown_format
    assert_raises(ArgumentError) { decode(:time, "02/01/2024") }
  end

  def test_json_from_text
    assert_equal({ "a" => [1, nil] }, decode(:json, '{"a":[1,null]}'))
  end

  def test_decoders_are_built_once
    assert_same Boto::Orm::Decoder.for(:time, :sqlite), Boto::Orm::Decoder.for(:time, :sqlite)
  end

  def test_unknown_type_and_dialect_are_rejected
    assert_raises(ArgumentError) { Boto::Orm::Decoder.for(:money, :sqlite) }
    assert_raises(ArgumentError) { Boto::Orm::Decoder.for(:integer, :mysql) }
  end

  def test_encode_writes_time_as_utc_text_with_microseconds
    time = Time.new(2024, 1, 2, 0, 4, 5.123456r, "-03:00")

    assert_equal "2024-01-02 03:04:05.123456", Boto::Orm::Decoder.encode(time)
  end

  def test_encode_then_decode_gives_the_same_time
    time = Time.utc(2024, 1, 2, 3, 4, 5, 123_456)

    assert_equal time, decode(:time, Boto::Orm::Decoder.encode(time))
  end

  def test_encode_writes_dates_decimals_and_booleans_for_sqlite
    assert_equal "2024-01-02", Boto::Orm::Decoder.encode(Date.new(2024, 1, 2))
    assert_equal "10.5", Boto::Orm::Decoder.encode(BigDecimal("10.50"))
    assert_equal 1, Boto::Orm::Decoder.encode(true)
    assert_equal 0, Boto::Orm::Decoder.encode(false)
  end

  def test_encode_writes_hash_and_array_as_json
    assert_equal '{"a":[1]}', Boto::Orm::Decoder.encode({ "a" => [1] })
    assert_equal "[1,\"x\"]", Boto::Orm::Decoder.encode([1, "x"])
  end

  def test_encode_passes_other_values_through
    assert_nil Boto::Orm::Decoder.encode(nil)
    assert_equal 7, Boto::Orm::Decoder.encode(7)
    assert_equal "text", Boto::Orm::Decoder.encode("text")
  end
end
