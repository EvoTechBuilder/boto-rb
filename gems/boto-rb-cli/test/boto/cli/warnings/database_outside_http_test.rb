# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class Boto::CLI::Warnings::DatabaseOutsideHttpTest < Minitest::Test
  LIBRARY = "catalog"
  LIBRARY_PATH = "libs/catalog"
  MIGRATIONS_NOTE = "note: libs/catalog has 1 migration but no :database; it is never applied.\n      " \
                    "Libraries do not own tables: move it to the project that owns the data."
  TWO_MIGRATIONS_NOTE = "note: libs/catalog has 2 migrations but no :database; it is never applied.\n      " \
                        "Libraries do not own tables: move it to the project that owns the data."
  CONFIG_NOTE = "note: libs/catalog has config/database.yml but no :database; it is never read.\n      " \
                "Libraries do not own tables: move it to the project that owns the data."

  def test_library_with_one_migration_gets_the_note
    assert_equal [MIGRATIONS_NOTE], warnings_for(%w[one.rb], template: :library)
  end

  def test_library_with_several_migrations_gets_the_plural_note
    assert_equal [TWO_MIGRATIONS_NOTE], warnings_for(%w[one.rb two.rb], template: :library)
  end

  def test_library_with_config_database_yml_gets_the_config_warning
    assert_equal [CONFIG_NOTE], warnings_for([], template: :library, config: true)
  end

  def test_library_with_migrations_and_config_gets_both_warnings
    assert_equal [MIGRATIONS_NOTE, CONFIG_NOTE], warnings_for(%w[one.rb], template: :library, config: true)
  end

  def test_library_without_migrations_or_config_has_no_warnings
    assert_empty warnings_for([], template: :library)
  end

  def test_http_project_owns_its_tables_and_has_no_warnings
    assert_empty warnings_for(%w[one.rb], template: :webapi, config: true)
  end

  def test_migrations_note_is_nil_for_an_http_project
    assert_nil note_for(%w[one.rb], template: :webapi)
  end

  def test_migrations_note_is_nil_without_migrations
    assert_nil note_for([], template: :library)
  end

  def test_error_message_is_the_explanation_without_the_note_prefix
    assert_equal MIGRATIONS_NOTE.delete_prefix(Boto::CLI::Warnings::DatabaseOutsideHttp::NOTE),
                 with_dir(%w[one.rb], template: :library) { |warning| warning.error_message }
  end

  def test_outside_http_is_true_only_for_non_http_templates
    project = project_for(:library)
    assert_predicate Boto::CLI::Warnings::DatabaseOutsideHttp.new(project: project, dir: "/x"), :outside_http?
    refute_predicate Boto::CLI::Warnings::DatabaseOutsideHttp.new(project: project_for(:webapi), dir: "/x"),
                     :outside_http?
  end

  private

  def warnings_for(migrations, template:, config: false)
    with_dir(migrations, template: template, config: config) { it.warnings }
  end

  def note_for(migrations, template:)
    with_dir(migrations, template: template) { it.migrations_note }
  end

  # Each migration file is written under the default migrations folder; config adds config/database.yml.
  def with_dir(migrations, template:, config: false)
    Dir.mktmpdir do |dir|
      migrations_dir = File.join(dir, "db", "migrations")
      FileUtils.mkdir_p(migrations_dir)
      migrations.each { File.write(File.join(migrations_dir, it), "") }
      write_config(dir) if config

      yield Boto::CLI::Warnings::DatabaseOutsideHttp.new(project: project_for(template), dir: dir)
    end
  end

  def write_config(dir)
    FileUtils.mkdir_p(File.join(dir, "config"))
    File.write(File.join(dir, "config", "database.yml"), "development:\n  url: sqlite::memory:\n")
  end

  def project_for(template)
    Boto::Project.new(name: LIBRARY, template: template, refs: [], line: 1)
  end
end
