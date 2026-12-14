# frozen_string_literal: true

require "test_helper"
require "support/botofile_helpers"

class Boto::BotofileIdsDatabaseTest < Minitest::Test
  include BotofileHelpers

  def test_ids_and_database_default_without_declaration
    solution = Boto::Botofile.parse(VALID)

    assert_equal [:integer, :sqlite], [solution.ids, solution.database]
    assert_equal [:integer, :sqlite], [solution.project("orders").ids, solution.project("orders").database]
  end

  def test_solution_ids_and_database_apply_to_projects_without_block
    source = <<~BOTO
      solution "shop"
      ids :uuid_v7
      database :sqlite
      project "domain", template: :library
    BOTO
    solution = Boto::Botofile.parse(source)

    assert_equal [:uuid_v7, :sqlite], [solution.ids, solution.database]
    assert_equal [:uuid_v7, :sqlite], [solution.project("domain").ids, solution.project("domain").database]
  end

  def test_project_block_overrides_solution_and_other_projects_keep_inheriting
    source = <<~BOTO
      solution "shop"
      ids :uuid_v7
      database :sqlite
      project "legado", template: :webapi do
        ids :integer
        database :postgres
      end
      project "catalogo", template: :webapi
    BOTO
    solution = Boto::Botofile.parse(source)

    assert_equal [:uuid_v7, :sqlite], [solution.ids, solution.database]
    assert_equal [:integer, :postgres], [solution.project("legado").ids, solution.project("legado").database]
    assert_equal [:uuid_v7, :sqlite], [solution.project("catalogo").ids, solution.project("catalogo").database]
  end

  def test_project_block_generators_tests_false
    source = <<~BOTO
      solution "shop"
      project "legado", template: :webapi do
        generators tests: false
      end
      project "catalogo", template: :webapi
    BOTO
    solution = Boto::Botofile.parse(source)

    refute solution.generate_tests?("legado")
    assert solution.generate_tests?("catalogo")
  end

  def test_invalid_solution_ids_lists_valid_values
    assert_invalid "Botofile:2: ids: must be one of integer, uuid_v7, uuid_v4", <<~BOTO
      solution "shop"
      ids :uuid
    BOTO
  end

  def test_invalid_solution_database_lists_valid_values
    assert_invalid "Botofile:2: database: must be one of postgres, sqlite", <<~BOTO
      solution "shop"
      database :oracle
    BOTO
  end

  def test_solution_ids_declared_twice_reports_line
    assert_invalid "Botofile:3: ids declared twice", <<~BOTO
      solution "shop"
      ids :integer
      ids :uuid_v4
    BOTO
  end

  def test_solution_database_declared_twice_reports_line
    assert_invalid "Botofile:3: database declared twice", <<~BOTO
      solution "shop"
      database :postgres
      database :sqlite
    BOTO
  end

  def test_invalid_ids_in_project_block_reports_line
    assert_invalid "Botofile:3: ids: must be one of integer, uuid_v7, uuid_v4", <<~BOTO
      solution "shop"
      project "legado", template: :webapi do
        ids :uuid_v9
      end
    BOTO
  end

  def test_ids_declared_twice_in_project_block_reports_line
    assert_invalid "Botofile:4: ids declared twice", <<~BOTO
      solution "shop"
      project "legado", template: :webapi do
        ids :integer
        ids :uuid_v7
      end
    BOTO
  end

  def test_database_declared_twice_in_project_block_reports_line
    assert_invalid "Botofile:4: database declared twice", <<~BOTO
      solution "shop"
      project "legado", template: :webapi do
        database :postgres
        database :sqlite
      end
    BOTO
  end
end
