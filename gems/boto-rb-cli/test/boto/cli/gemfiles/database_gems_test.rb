# frozen_string_literal: true

require "test_helper"

class Boto::CLI::DatabaseGemsTest < Minitest::Test
  def test_declarations_pair_boto_rb_data_with_the_driver_gem
    declarations = Boto::CLI::Gemfiles::DatabaseGems.declarations(:postgres)

    assert_equal %w[boto-rb-data pg], declarations.keys
    assert_equal %(gem "pg", "~> 1.5"), declarations["pg"]
    assert_equal %(gem "boto-rb-data", "~> #{Boto::CLI::VERSION}", require: "boto/database"),
                 declarations["boto-rb-data"]
  end

  def test_driver_declaration_uses_the_gem_of_each_driver
    assert_equal %(gem "sqlite3", "~> 2.0"), Boto::CLI::Gemfiles::DatabaseGems.driver_declaration(:sqlite)
    assert_equal %(gem "mysql2", "~> 0.5"), Boto::CLI::Gemfiles::DatabaseGems.driver_declaration(:mysql)
  end
end
