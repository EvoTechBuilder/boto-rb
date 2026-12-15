# frozen_string_literal: true

require "test_helper"
require "support/botofile_helpers"

class Boto::BotofileTimeZoneTest < Minitest::Test
  include BotofileHelpers

  def test_time_zone_and_database_time_zone_default_to_nil_without_declaration
    solution = Boto::Botofile.parse(VALID)

    assert_nil solution.time_zone
    assert_nil solution.database_time_zone
  end

  def test_time_zone_declared_alone_leaves_database_time_zone_nil
    solution = Boto::Botofile.parse(<<~BOTO)
      solution "shop"
      time_zone "America/Sao_Paulo"
      project "domain", template: :library
    BOTO

    assert_equal "America/Sao_Paulo", solution.time_zone
    assert_nil solution.database_time_zone
  end

  def test_time_zone_declared_with_database_keeps_both_names
    solution = Boto::Botofile.parse(<<~BOTO)
      solution "shop"
      time_zone "America/Sao_Paulo", database: "UTC"
      project "domain", template: :library
    BOTO

    assert_equal %w[America/Sao_Paulo UTC], [solution.time_zone, solution.database_time_zone]
    assert_predicate solution.time_zone, :frozen?
  end

  def test_invalid_time_zone_suggests_the_closest_name
    assert_invalid %(Botofile:2: unknown time zone "America/Sao_Paul"; did you mean "America/Sao_Paulo"?), <<~BOTO
      solution "shop"
      time_zone "America/Sao_Paul"
    BOTO
  end

  def test_invalid_database_time_zone_points_to_its_line
    assert_invalid %(Botofile:2: unknown time zone "UTCC"; did you mean "UTC"?), <<~BOTO
      solution "shop"
      time_zone "America/Sao_Paulo", database: "UTCC"
    BOTO
  end

  def test_time_zone_must_be_a_string
    assert_invalid "Botofile:2: time_zone: must be a String", <<~BOTO
      solution "shop"
      time_zone :america_sao_paulo
    BOTO
  end

  def test_database_time_zone_must_be_a_string
    assert_invalid "Botofile:2: database: must be a String", <<~BOTO
      solution "shop"
      time_zone "America/Sao_Paulo", database: 0
    BOTO
  end

  def test_time_zone_declared_twice_points_to_the_second_line
    assert_invalid "Botofile:3: time_zone declared twice", <<~BOTO
      solution "shop"
      time_zone "America/Sao_Paulo"
      time_zone "UTC"
    BOTO
  end
end
