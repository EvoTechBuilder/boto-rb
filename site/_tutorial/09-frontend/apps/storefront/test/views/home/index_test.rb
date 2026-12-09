# frozen_string_literal: true

require "test_helper"

class StorefrontHomeViewTest < Minitest::Test
  def test_mount_takes_the_count_and_renders_it
    view = Storefront::Views::Home::Index.build({ count: 3 })

    assert_equal 3, view.count
    assert_includes Boto::Component.render(view), "Count: 3"
  end
end
