# frozen_string_literal: true

require "test_helper"
require "support/fake_invoker"

class KitchenCurrentUserComponentTest < Minitest::Test
  USER = { id: 2, email: "cook@kitchen.example", role: "cook" }.freeze

  def test_shows_the_email_and_the_role_of_the_session_user
    component = Kitchen::Components::CurrentUser.build(invoker: FakeInvoker.new(Kitchen::Me::Show => USER))

    html = Boto::Component.render(component)

    assert_includes html, "cook@kitchen.example"
    assert_includes html, "cozinheiro"
  end

  def test_the_logout_form_posts_to_logout_with_the_csrf_token
    invoker = FakeInvoker.new(Kitchen::Me::Show => USER)
    invoker.csrf_token = "masked-token"
    component = Kitchen::Components::CurrentUser.build(invoker:)

    html = Boto::Component.render(component)

    assert_includes html, 'method="post" action="/logout"'
    assert_includes html, 'name="authenticity_token" value="masked-token"'
  end

  def test_the_waiter_role_is_shown_as_garcom
    waiter = USER.merge(role: "waiter")
    component = Kitchen::Components::CurrentUser.build(invoker: FakeInvoker.new(Kitchen::Me::Show => waiter))

    assert_includes Boto::Component.render(component), "garçom"
  end

  def test_without_an_invoker_the_source_is_refused
    error = assert_raises(ArgumentError) { Kitchen::Components::CurrentUser.build }

    assert_includes error.message, "no endpoint invoker"
  end
end
