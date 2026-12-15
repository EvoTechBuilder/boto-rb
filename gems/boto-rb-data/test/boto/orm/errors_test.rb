# frozen_string_literal: true

require "test_helper"

class ErrorsTest < Minitest::Test
  def test_every_constraint_violation_is_a_constraint_violation_and_an_error
    [Boto::Orm::UniqueViolation, Boto::Orm::ForeignKeyViolation, Boto::Orm::NotNullViolation].each do |klass|
      assert_operator klass, :<, Boto::Orm::ConstraintViolation
      assert_operator klass, :<, Boto::Orm::Error
    end
  end

  def test_connection_and_pool_errors_are_errors
    assert_operator Boto::Orm::ConnectionError, :<, Boto::Orm::Error
    assert_operator Boto::Orm::PoolTimeout, :<, Boto::Orm::Error
  end

  def test_error_is_a_standard_error
    assert_operator Boto::Orm::Error, :<, StandardError
  end
end
