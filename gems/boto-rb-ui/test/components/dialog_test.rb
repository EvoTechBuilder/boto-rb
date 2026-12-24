# frozen_string_literal: true

require "test_helper"

class DialogTest < Minitest::Test
  def render(**attrs) = Boto::Component.render(Boto::UI::Core::Components::Dialog.build(**attrs))

  def test_the_title_is_escaped
    html = render(title: "<b>Excluir</b>")

    assert_includes html, "&lt;b&gt;Excluir&lt;/b&gt;"
    refute_includes html, "<b>Excluir</b>"
  end

  def test_an_open_dialog_says_so_to_the_hook
    assert_includes render(title: "Oi", open: true), 'data-open="true"'
  end

  def test_a_closed_dialog_has_no_data_open
    refute_includes render(title: "Oi", open: false), "data-open"
  end
end
