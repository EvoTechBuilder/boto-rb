# frozen_string_literal: true

require "test_helper"

class SelectTest < Minitest::Test
  def render = Boto::Component.render(Boto::UI::Core::Components::Select.build)

  def test_the_select_wraps_itself_in_the_ui_select_class
    assert_includes render, 'class="ui-select"'
  end

  def test_the_select_points_the_hook_at_core_select
    assert_includes render, 'data-hook="core/select"'
  end
end
