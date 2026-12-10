# frozen_string_literal: true

require "test_helper"

class KitchenThemeComponentTest < Minitest::Test
  def test_the_default_theme_is_light_and_the_button_offers_dark
    theme = Kitchen::Components::Theme.build

    assert_equal "light", theme.theme
    assert_includes Boto::Component.render(theme), "Tema escuro"
  end

  def test_toggle_switches_between_light_and_dark
    theme = Kitchen::Components::Theme.build

    theme.toggle
    assert_equal "dark", theme.theme
    assert_includes Boto::Component.render(theme), "Tema claro"

    theme.toggle
    assert_equal "light", theme.theme
  end
end
