# frozen_string_literal: true

require "test_helper"

class Boto::CLI::VersionRangeTest < Minitest::Test
  def satisfiable?(*requirements) = Boto::CLI::Gemfiles::VersionRange.satisfiable?(requirements)

  def test_no_requirement_accepts_any_version
    assert_predicate self, :satisfiable?
  end

  def test_pessimistic_requirements_that_overlap_are_satisfiable
    assert satisfiable?(">= 6.0", "~> 6.19")
  end

  def test_pessimistic_requirements_on_different_minors_are_not
    refute satisfiable?("~> 3.1", "~> 3.0.0")
  end

  def test_pessimistic_bump_uses_the_next_major_when_the_version_has_one_segment
    assert satisfiable?("~> 3", ">= 3.9")
    refute satisfiable?("~> 3", ">= 4")
  end

  def test_equal_and_not_equal_on_the_same_version_conflict
    refute satisfiable?("= 1.0", "!= 1.0")
  end

  def test_exclusive_bounds_on_the_same_version_conflict
    refute satisfiable?("> 1.0", "< 1.0")
  end

  def test_inclusive_bounds_on_the_same_version_are_satisfiable
    assert satisfiable?(">= 1.0", "<= 1.0")
  end

  def test_exclusion_leaves_room_for_other_versions
    assert satisfiable?(">= 1.0", "!= 1.0")
  end

  def test_one_exclusive_end_on_the_same_version_conflicts_with_inclusive_one
    refute satisfiable?(">= 1.0", "< 1.0")
  end

  def test_tighter_exclusive_lower_bound_wins_on_a_tie
    refute satisfiable?("> 2.0", ">= 2.0", "<= 2.0")
  end
end
