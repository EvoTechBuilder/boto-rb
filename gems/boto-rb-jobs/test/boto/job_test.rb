# frozen_string_literal: true

require "test_helper"
require "net/http"

module JobTestShop
  module Jobs
    class SendReceipt < Boto::Job
      queue :mailers
      param :order_id, Integer
      param :requested_by, String, required: false, identifying: false
      retry_on Net::OpenTimeout, attempts: 3

      def perform(order_id:, requested_by: nil) = [order_id, requested_by]
    end

    class Fails < Boto::Job
      def perform(**) = Boto::Operation::Result.failure(:rate_limited, "too many requests")
    end

    class Succeeds < Boto::Job
      def perform(**) = Boto::Operation::Result.success(:done)
    end
  end
end

class JobTest < Minitest::Test
  def test_perform_now_calls_perform_with_the_coerced_params
    assert_equal [42, nil], JobTestShop::Jobs::SendReceipt.perform_now(order_id: "42")
  end

  def test_perform_now_accepts_string_keys
    assert_equal [7, "ana"], JobTestShop::Jobs::SendReceipt.perform_now("order_id" => 7, "requested_by" => "ana")
  end

  def test_a_missing_required_param_is_an_invalid_params_error
    error = assert_raises(Boto::Job::InvalidParams) { JobTestShop::Jobs::SendReceipt.perform_now }

    assert_includes error.message, "JobTestShop::Jobs::SendReceipt"
    assert_includes error.message, "order_id"
  end

  def test_the_error_names_the_param_but_not_the_received_value
    error = assert_raises(Boto::Job::InvalidParams) do
      JobTestShop::Jobs::SendReceipt.perform_now(order_id: "secret-value")
    end

    refute_includes error.message, "secret-value"
  end

  def test_invalid_params_are_not_an_http_error
    error = assert_raises(Boto::Job::InvalidParams) { JobTestShop::Jobs::SendReceipt.perform_now(order_id: "x") }

    assert_kind_of Boto::Jobs::Error, error
    refute_kind_of Boto::Error, error
  end

  def test_a_failed_result_raises_failed_with_the_code
    error = assert_raises(Boto::Job::Failed) { JobTestShop::Jobs::Fails.perform_now }

    assert_equal :rate_limited, error.code
    assert_equal "too many requests", error.message
  end

  def test_a_successful_result_is_returned
    result = JobTestShop::Jobs::Succeeds.perform_now

    assert_predicate result, :success?
    assert_equal :done, result.value
  end

  def test_perform_of_the_base_class_must_be_implemented
    job = Class.new(Boto::Job)

    error = assert_raises(NotImplementedError) { job.perform_now }

    assert_includes error.message, "must implement perform"
  end
end
