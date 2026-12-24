# frozen_string_literal: true

require "test_helper"
require "bigdecimal"
require "date"
require "json"

class JobParamsTest < Minitest::Test
  JOB = "JobParamsTest::Job"

  def params
    job_params = Boto::Job::Params.new
    job_params.declare(:order_id, Integer)
    job_params.declare(:note, String, required: false, identifying: false)
    job_params.declare(:limit, Integer, default: 10)
    job_params
  end

  def test_declare_refuses_attachments_and_files_even_in_a_list
    assert_raises(ArgumentError) { Boto::Job::Params.new.declare(:file, Boto::Attachment) }
    assert_raises(ArgumentError) { Boto::Job::Params.new.declare(:files, [Boto::FormFile]) }
  end

  def test_coerce_accepts_symbol_and_string_keys
    assert_equal({ order_id: 3, note: nil, limit: 10 }, params.coerce({ order_id: 3 }, job: JOB))
    assert_equal({ order_id: 3, note: nil, limit: 10 }, params.coerce({ "order_id" => 3 }, job: JOB))
  end

  def test_coerce_applies_the_default
    assert_equal 25, params.coerce({ order_id: 1, limit: 25 }, job: JOB)[:limit]
  end

  def test_an_unknown_param_is_an_invalid_params_error
    error = assert_raises(Boto::Job::InvalidParams) do
      params.coerce({ order_id: 1, extra: true }, job: JOB)
    end

    assert_includes error.message, "extra"
  end

  def test_a_wrong_type_is_an_invalid_params_error_without_the_value
    error = assert_raises(Boto::Job::InvalidParams) { params.coerce({ order_id: "x-secret" }, job: JOB) }

    assert_includes error.message, "order_id"
    refute_includes error.message, "x-secret"
  end

  def test_a_missing_required_param_is_an_invalid_params_error
    error = assert_raises(Boto::Job::InvalidParams) { params.coerce({}, job: JOB) }

    assert_includes error.message, "order_id is required"
  end

  def test_identifying_keeps_only_the_identifying_params
    values = params.coerce({ order_id: 1, note: "x" }, job: JOB)

    assert_equal({ order_id: 1, limit: 10 }, params.identifying(values))
  end

  def test_dump_and_load_round_trip_through_json
    typed = typed_params
    values = typed.coerce(typed_input, job: JOB)
    json = JSON.parse(JSON.generate(typed.dump(values)))

    assert_equal values, typed.load(json, job: JOB)
  end

  def test_dump_keeps_nil_for_absent_optional_params
    assert_nil params.dump(params.coerce({ order_id: 1 }, job: JOB))["note"]
  end

  private

  def typed_params
    typed = Boto::Job::Params.new
    typed.declare(:count, Integer)
    typed.declare(:name, String)
    typed.declare(:ratio, Float)
    typed.declare(:price, BigDecimal)
    typed.declare(:active, Boto::Boolean)
    typed.declare(:day, Date)
    typed.declare(:at, Time)
    typed.declare(:ids, [Integer])
    typed.declare(:mode, String, default: "fast")
    typed
  end

  def typed_input
    {
      count: 3, name: "ana", ratio: 0.1, price: BigDecimal("12.50"), active: false,
      day: Date.new(2026, 12, 23), at: Time.utc(2026, 12, 23, 10, 0, 0, 123_000), ids: [1, 2]
    }
  end
end
