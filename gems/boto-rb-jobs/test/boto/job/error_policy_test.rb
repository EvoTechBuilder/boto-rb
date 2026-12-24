# frozen_string_literal: true

require "test_helper"
require "net/http"

class JobErrorPolicyTest < Minitest::Test
  RATE_LIMITED = Boto::Job::Failed.new(Boto::Operation::Failure.new(code: :rate_limited, message: nil, details: {}))
  OTHER_FAILURE = Boto::Job::Failed.new(Boto::Operation::Failure.new(code: :other, message: nil, details: {}))

  def test_attempts_count_the_first_try
    policy = Boto::Job::ErrorPolicy.new.retry_on(Net::OpenTimeout, attempts: 5, wait: 0)
    error = Net::OpenTimeout.new

    assert_equal :retry, policy.decide(error, attempt: 4).action
    assert_equal :fail, policy.decide(error, attempt: 5).action
  end

  def test_the_wait_doubles_on_each_attempt
    policy = Boto::Job::ErrorPolicy.new.retry_on(IOError, attempts: 5, wait: 2)

    assert_equal [2, 4, 8, 16], (1..4).map { policy.decide(IOError.new, attempt: it).wait }
  end

  def test_the_wait_is_capped_at_one_hour
    policy = Boto::Job::ErrorPolicy.new.retry_on(IOError, attempts: 100, wait: 2)

    assert_equal 3600, policy.decide(IOError.new, attempt: 30).wait
  end

  def test_a_zero_wait_means_no_wait
    policy = Boto::Job::ErrorPolicy.new.retry_on(IOError, attempts: 3, wait: 0)

    assert_equal 0, policy.decide(IOError.new, attempt: 1).wait
  end

  def test_the_default_wait_is_one_second
    policy = Boto::Job::ErrorPolicy.new.retry_on(IOError, attempts: 3)

    assert_equal 1, policy.decide(IOError.new, attempt: 1).wait
  end

  def test_a_subclass_of_a_declared_class_matches
    policy = Boto::Job::ErrorPolicy.new.retry_on(StandardError, attempts: 2, wait: 0)

    assert_equal :retry, policy.decide(ArgumentError.new, attempt: 1).action
  end

  def test_a_discarded_error_is_not_retried_nor_counted_as_failure
    policy = Boto::Job::ErrorPolicy.new.discard_on(IOError)

    assert_equal :discard, policy.decide(IOError.new, attempt: 1).action
  end

  def test_an_unmatched_error_fails
    policy = Boto::Job::ErrorPolicy.new.retry_on(IOError, attempts: 3)

    assert_equal :fail, policy.decide(ZeroDivisionError.new, attempt: 1).action
  end

  def test_the_last_declared_matching_rule_wins
    retry_then_discard = Boto::Job::ErrorPolicy.new.retry_on(IOError, attempts: 3).discard_on(IOError)
    discard_then_retry = Boto::Job::ErrorPolicy.new.discard_on(IOError).retry_on(IOError, attempts: 3, wait: 0)

    assert_equal :discard, retry_then_discard.decide(IOError.new, attempt: 1).action
    assert_equal :retry, discard_then_retry.decide(IOError.new, attempt: 1).action
  end

  def test_a_symbol_matches_the_code_of_a_failed_result_only
    policy = Boto::Job::ErrorPolicy.new.retry_on(:rate_limited, attempts: 3, wait: 0)

    assert_equal :retry, policy.decide(RATE_LIMITED, attempt: 1).action
    assert_equal :fail, policy.decide(OTHER_FAILURE, attempt: 1).action
    assert_equal :fail, policy.decide(RuntimeError.new("rate_limited"), attempt: 1).action
  end

  def test_declaring_a_rule_returns_a_new_policy
    base = Boto::Job::ErrorPolicy.new
    extended = base.discard_on(IOError)

    assert_equal :fail, base.decide(IOError.new, attempt: 1).action
    assert_equal :discard, extended.decide(IOError.new, attempt: 1).action
  end

  def test_attempts_must_be_an_integer_of_at_least_one
    policy = Boto::Job::ErrorPolicy.new

    assert_raises(ArgumentError) { policy.retry_on(IOError, attempts: 0) }
    assert_raises(ArgumentError) { policy.retry_on(IOError, attempts: "3") }
    assert_raises(ArgumentError) { policy.retry_on(IOError, attempts: 1.5) }
  end

  def test_wait_must_be_a_number_of_at_least_zero
    policy = Boto::Job::ErrorPolicy.new

    assert_raises(ArgumentError) { policy.retry_on(IOError, attempts: 2, wait: -1) }
    assert_raises(ArgumentError) { policy.retry_on(IOError, attempts: 2, wait: "1") }
  end

  def test_targets_must_be_exception_classes_or_symbols_and_not_empty
    policy = Boto::Job::ErrorPolicy.new

    assert_raises(ArgumentError) { policy.discard_on }
    assert_raises(ArgumentError) { policy.discard_on("IOError") }
    assert_raises(ArgumentError) { policy.discard_on(String) }
  end
end
