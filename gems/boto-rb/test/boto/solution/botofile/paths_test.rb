# frozen_string_literal: true

require "test_helper"
require "support/botofile_helpers"

class Boto::BotofilePathsTest < Minitest::Test
  include BotofileHelpers

  def test_paths_keyword_sets_project_folders
    source = <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi, paths: { models: "domain/models", ignore: %w[scripts] }
    BOTO
    paths = Boto::Botofile.parse(source).project("pedidos").paths

    assert_equal({ models: "domain/models", ignore: %w[scripts] }, paths)
    assert_predicate paths, :frozen?
    assert_predicate paths[:models], :frozen?
  end

  def test_paths_block_sets_project_folders
    source = <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi do
        paths models: "domain/models", migrations: "infra/db/migrations"
      end
    BOTO

    assert_equal({ models: "domain/models", migrations: "infra/db/migrations" },
                 Boto::Botofile.parse(source).project("pedidos").paths)
  end

  def test_paths_default_to_empty_without_declaration
    assert_equal({}, Boto::Botofile.parse(VALID).project("orders").paths)
  end

  def test_paths_migrations_may_live_under_db
    source = <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi, paths: { migrations: "db/schema" }
    BOTO

    assert_equal({ migrations: "db/schema" }, Boto::Botofile.parse(source).project("pedidos").paths)
  end

  def test_paths_declared_on_keyword_and_block_is_refused_at_block_line
    assert_invalid "Botofile:3: paths declared twice", <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi, paths: { models: "domain" } do
        paths schemas: "contratos"
      end
    BOTO
  end

  def test_paths_declared_twice_in_block_reports_line
    assert_invalid "Botofile:4: paths declared twice", <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi do
        paths models: "domain"
        paths schemas: "contratos"
      end
    BOTO
  end

  def test_paths_must_be_a_hash_and_reports_line
    assert_invalid "Botofile:2: paths must be a Hash", <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi, paths: "domain"
    BOTO
  end

  def test_paths_unknown_option_reports_line
    assert_invalid %(Botofile:2: unknown paths option "views"), <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi, paths: { views: "views" }
    BOTO
  end

  def test_paths_value_must_be_a_string_and_reports_line
    assert_invalid "Botofile:3: paths models: must be a String", <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi do
        paths models: :domain
      end
    BOTO
  end

  def test_paths_ignore_must_be_a_list_of_strings_and_reports_line
    assert_invalid "Botofile:2: paths ignore: must be a list of folders", <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi, paths: { ignore: "scripts" }
    BOTO
  end

  def test_paths_folder_must_be_relative_without_parent_reports_line
    assert_invalid %(Botofile:2: paths models: "../outro/models" must be a relative folder inside the project), <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi, paths: { models: "../outro/models" }
    BOTO
  end

  def test_paths_folder_must_not_be_absolute_and_reports_line
    assert_invalid %(Botofile:2: paths models: "/tmp/models" must be a relative folder inside the project), <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi, paths: { models: "/tmp/models" }
    BOTO
  end

  def test_paths_folder_must_not_be_the_project_itself_or_have_empty_segments
    ['.', 'domain/./models', 'domain//models'].each do |folder|
      assert_invalid %(Botofile:2: paths models: "#{folder}" must be a relative folder inside the project), <<~BOTO
        solution "shop"
        project "pedidos", template: :webapi, paths: { models: "#{folder}" }
      BOTO
    end
  end

  def test_paths_ignore_entries_must_be_relative_and_report_line
    assert_invalid %(Botofile:2: paths ignore: "../x" must be a relative folder inside the project), <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi, paths: { ignore: %w[../x] }
    BOTO
  end

  def test_paths_folder_in_reserved_dir_reports_line
    assert_invalid %(Botofile:2: paths models: "config/models" is a reserved folder), <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi, paths: { models: "config/models" }
    BOTO
  end

  def test_paths_migrations_outside_db_in_reserved_dir_reports_line
    assert_invalid %(Botofile:2: paths migrations: "test/migrations" is a reserved folder), <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi, paths: { migrations: "test/migrations" }
    BOTO
  end

  def test_paths_two_kinds_on_same_folder_reports_line
    assert_invalid %(Botofile:2: paths models and schemas use the same folder "domain"), <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi, paths: { models: "domain", schemas: "domain" }
    BOTO
  end

  def test_paths_kind_moved_onto_default_folder_of_another_kind_reports_line
    assert_invalid %(Botofile:2: paths models and schemas use the same folder "schemas"), <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi, paths: { models: "schemas" }
    BOTO
  end
end
