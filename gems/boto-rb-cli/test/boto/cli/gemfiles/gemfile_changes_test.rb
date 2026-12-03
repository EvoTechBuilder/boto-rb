# frozen_string_literal: true

require "test_helper"

class Boto::CLI::GemfileChangesTest < Minitest::Test
  BEFORE = <<~GEMFILE
    # Generated header
    gem "rack", "~> 3.1", group: :boto_project_pedidos
    gem "money", "~> 6.19", group: :boto_project_pedidos

    gem "old_gem", group: :boto_project_pedidos
  GEMFILE
  AFTER = <<~GEMFILE
    # Generated header
    gem "rack", "~> 3.0", group: :boto_project_pedidos
    gem "money", "~> 6.19", group: :boto_project_pedidos
    gem "stripe", group: :boto_project_pedidos
  GEMFILE

  def test_reports_added_removed_and_changed_gems_in_alphabetical_order
    assert_equal ["- old_gem", "~ rack", "+ stripe"], changes(BEFORE, AFTER)
  end

  def test_missing_before_text_reports_every_gem_as_added
    assert_equal ["+ money", "+ rack", "+ stripe"], changes(nil, AFTER)
  end

  def test_identical_texts_report_nothing
    assert_empty changes(AFTER, AFTER)
  end

  private

  def changes(before, after) = Boto::CLI::Gemfiles::GemfileChanges.new(before, after).lines
end
