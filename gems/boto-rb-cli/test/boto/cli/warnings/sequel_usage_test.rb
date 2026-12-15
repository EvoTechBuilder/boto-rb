# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class Boto::CLI::Warnings::SequelUsageTest < Minitest::Test
  PROJECT = "tasks"
  REPOSITORY = "src/repositories/card_repository.rb"
  REPOSITORY_SOURCE = "class CardRepository\n  def open\n    Sequel.ilike(:title, 'x')\n  end\nend\n"
  MESSAGE = "apps/tasks/src/repositories/card_repository.rb:3 uses Sequel directly; Boto 3.0 replaces " \
            "Sequel with its own database layer in boto-rb-data (see proposal 0071)"

  def test_sequel_call_in_a_repository_warns_with_file_and_line
    assert_equal [MESSAGE], warnings_for(REPOSITORY => REPOSITORY_SOURCE)
  end

  def test_comment_line_with_sequel_does_not_warn
    source = "# Sequel is gone in 3.0\nclass CardRepository\nend\n"

    assert_empty warnings_for(REPOSITORY => source)
  end

  def test_project_without_sequel_has_no_warnings
    assert_empty warnings_for(REPOSITORY => "class CardRepository\nend\n")
  end

  def test_file_with_accents_under_a_non_utf8_locale_still_warns
    previous = Encoding.default_external
    Encoding.default_external = Encoding::US_ASCII
    source = "# Repositório de cartões\nclass CardRepository\n  def open\n    Sequel.ilike(:title, 'x')\n  end\nend\n"

    assert_equal [MESSAGE.sub(":3 ", ":4 ")], warnings_for(REPOSITORY => source)
  ensure
    Encoding.default_external = previous
  end

  def test_sequel_in_a_migration_warns
    migration = "db/migrations/20261211120000_create_cards.rb"

    assert_equal ["apps/tasks/db/migrations/20261211120000_create_cards.rb:1 uses Sequel directly; " \
                  "Boto 3.0 replaces Sequel with its own database layer in boto-rb-data (see proposal 0071)"],
                 warnings_for(migration => "Sequel.migration do\nend\n")
  end

  def test_flat_layout_warns_in_code_but_not_in_tests
    source = { "models/card.rb" => "Sequel::Model\n", "test/card_test.rb" => "Sequel::Model\n" }

    assert_equal ["apps/tasks/models/card.rb:1 uses Sequel directly; Boto 3.0 replaces Sequel with its own database " \
                  "layer in boto-rb-data (see proposal 0071)"],
                 warnings_for(source)
  end

  private

  def warnings_for(files)
    Dir.mktmpdir do |dir|
      files.each { write(dir, _1, _2) }
      Boto::CLI::Warnings::SequelUsage.new(project: project, dir: dir).warnings
    end
  end

  def write(dir, relative_path, content)
    path = File.join(dir, relative_path)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end

  def project
    Boto::Project.new(name: PROJECT, template: :webapi, refs: [], line: 1)
  end
end
