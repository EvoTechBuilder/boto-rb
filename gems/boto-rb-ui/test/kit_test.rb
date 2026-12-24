# frozen_string_literal: true

require "test_helper"

class KitTest < Minitest::Test
  def kit = Boto::Web::UI.kit_of(Boto::UI::Core::Components::Dialog)

  def test_the_kit_loads_with_its_name_and_prefix
    assert_equal :core, kit.name
    assert_equal "ui", kit.prefix
  end

  def test_the_dialog_takes_the_prefixed_selector
    assert_equal "ui-dialog", kit.selector_for(Boto::UI::Core::Components::Dialog.definition.selector)
  end
end
