# frozen_string_literal: true

require "test_helper"
require_relative "../../support/view_invoker"

class KitchenLoginViewTest < Minitest::Test
  DEMO = [{ role: "waiter", login: "waiter@kitchen.example", password: "demo-password-2026" }].freeze

  def test_mount_renders_the_form_with_the_csrf_token_of_the_request
    view = Kitchen::Views::Login::Show.build({ demo: [] }, invoker: KitchenViewInvoker.new(csrf: "masked-token"))

    html = Boto::Component.render(view)

    assert_includes html, 'action="/login"'
    assert_includes html, 'value="masked-token"'
    refute_includes html, "Acesso de demonstração"
  end

  def test_the_demo_box_shows_the_accounts_when_there_are_some
    view = Kitchen::Views::Login::Show.build({ demo: DEMO })

    html = Boto::Component.render(view)

    assert_includes html, "Acesso de demonstração"
    assert_includes html, "waiter@kitchen.example"
  end

  def test_fill_puts_the_demo_email_in_the_field
    view = Kitchen::Views::Login::Show.build({ demo: DEMO })

    view.fill(role: "waiter")

    assert_equal "waiter@kitchen.example", view.email
  end

  def test_fill_does_nothing_without_a_demo_account
    view = Kitchen::Views::Login::Show.build({ demo: [] })

    view.fill(role: "waiter")

    assert_equal "", view.email
  end
end
