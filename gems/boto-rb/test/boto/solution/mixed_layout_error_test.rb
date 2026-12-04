# frozen_string_literal: true

require "test_helper"

class Boto::MixedLayoutErrorTest < Minitest::Test
  def test_message_has_one_line_per_project_with_its_outside_folders
    entries = {
      Boto::Project.new(name: "vendas", template: :webapi, refs: [], line: 1) => %w[endpoints models],
      Boto::Project.new(name: "painel", template: :webapi, refs: [], line: 2) => %w[schemas]
    }

    expected = <<~MESSAGE.chomp
      project "vendas" has src/ and code outside it (endpoints, models): move these folders into apps/vendas/src/
      project "painel" has src/ and code outside it (schemas): move these folders into apps/painel/src/
    MESSAGE

    assert_equal expected, Boto::MixedLayoutError.new(entries).message
  end

  def test_exposes_project_names
    entries = { Boto::Project.new(name: "vendas", template: :webapi, refs: [], line: 1) => %w[endpoints] }

    error = Boto::MixedLayoutError.new(entries)

    assert_equal ["vendas"], error.projects
    assert_kind_of StandardError, error
  end
end
