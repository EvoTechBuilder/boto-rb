# frozen_string_literal: true

require "test_helper"

class ErrorTargetsTest < Minitest::Test
  def failed(code) = Boto::Job::Failed.new(Boto::Operation::Failure.new(code:))

  def test_a_class_matches_its_instances_and_subclasses
    assert Boto::Job::ErrorTargets.match_any?([IOError], IOError.new)
    assert Boto::Job::ErrorTargets.match_any?([IOError], EOFError.new)
    refute Boto::Job::ErrorTargets.match_any?([IOError], StandardError.new)
  end

  def test_a_symbol_matches_a_failed_with_that_code_only
    assert Boto::Job::ErrorTargets.match_any?([:missing_tax_id], failed(:missing_tax_id))
    refute Boto::Job::ErrorTargets.match_any?([:missing_tax_id], failed(:other))
    refute Boto::Job::ErrorTargets.match_any?([:missing_tax_id], IOError.new)
  end

  def test_validate_refuses_an_empty_list_and_other_kinds
    assert_raises(ArgumentError) { Boto::Job::ErrorTargets.validate([]) }
    assert_raises(ArgumentError) { Boto::Job::ErrorTargets.validate(["IOError"]) }
    assert_raises(ArgumentError) { Boto::Job::ErrorTargets.validate([String]) }
  end

  def test_validate_returns_the_targets_frozen
    assert_predicate Boto::Job::ErrorTargets.validate([IOError, :code]), :frozen?
  end
end
