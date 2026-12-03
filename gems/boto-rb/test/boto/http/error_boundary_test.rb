# frozen_string_literal: true

require "test_helper"

class Boto::ErrorBoundaryTest < Minitest::Test
  OK = [200, {}, ["ok"]].freeze
  ON_ERROR = ->(error) { [500, {}, [error.message]] }

  def test_without_on_error_returns_the_same_app
    app = ->(_env) { OK }

    assert_same app, Boto::ErrorBoundary.wrap(app, nil)
  end

  def test_passes_the_response_through
    assert_same OK, Boto::ErrorBoundary.wrap(->(_env) { OK }, ON_ERROR).call({})
  end

  def test_answers_a_standard_error_with_on_error
    assert_equal [500, {}, ["boom"]], Boto::ErrorBoundary.wrap(->(_env) { raise "boom" }, ON_ERROR).call({})
  end

  def test_answers_a_not_implemented_error_too
    app = ->(_env) { raise NotImplementedError, "todo" }

    assert_equal [500, {}, ["todo"]], Boto::ErrorBoundary.wrap(app, ON_ERROR).call({})
  end

  def test_wrap_records_the_standard_error_in_env
    env = {}
    Boto::ErrorBoundary.wrap(->(_env) { raise "boom" }, ON_ERROR).call(env)

    assert_equal "boom", env[Boto::ErrorBoundary::ERROR_KEY].message
  end

  def test_wrap_does_not_record_a_boto_error_in_env
    env = {}
    app = ->(_env) { raise Boto::Error::Forbidden, "denied" }
    Boto::ErrorBoundary.wrap(app, ON_ERROR).call(env)

    refute env.key?(Boto::ErrorBoundary::ERROR_KEY)
  end

  def test_remember_returns_the_error_it_was_given
    error = RuntimeError.new("boom")

    assert_same error, Boto::ErrorBoundary.remember({}, error)
  end
end
