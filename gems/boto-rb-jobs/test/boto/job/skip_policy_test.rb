# frozen_string_literal: true

require "test_helper"

class SkipPolicyTest < Minitest::Test
  def failed(code) = Boto::Job::Failed.new(Boto::Operation::Failure.new(code:))

  def test_skips_the_declared_codes_and_classes
    policy = Boto::Job::SkipPolicy.new([:missing_tax_id, KeyError], 10)

    assert policy.skippable?(failed(:missing_tax_id))
    assert policy.skippable?(KeyError.new)
    refute policy.skippable?(failed(:other))
    refute policy.skippable?(IOError.new)
  end

  def test_keeps_the_limit
    assert_equal 10, Boto::Job::SkipPolicy.new([:x], 10).limit
  end

  def test_the_limit_is_required_to_be_an_integer_of_at_least_one
    assert_raises(ArgumentError) { Boto::Job::SkipPolicy.new([:x], 0) }
    assert_raises(ArgumentError) { Boto::Job::SkipPolicy.new([:x], 1.5) }
    assert_raises(ArgumentError) { Boto::Job::SkipPolicy.new([:x], nil) }
  end

  def test_at_least_one_target_is_required
    assert_raises(ArgumentError) { Boto::Job::SkipPolicy.new([], 1) }
  end

  def test_the_policy_is_frozen
    assert_predicate Boto::Job::SkipPolicy.new([:x], 1), :frozen?
  end
end
