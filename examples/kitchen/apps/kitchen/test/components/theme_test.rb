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

  def test_the_hook_carries_the_theme_and_no_label
    theme = Kitchen::Components::Theme.build
    theme.toggle

    html = Boto::Component.render(theme)

    assert_includes html, '<span data-hook="theme" hidden data-theme="dark"></span>'
  end
end
