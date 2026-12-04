# frozen_string_literal: true

require "test_helper"

class ManagementUiTest < Minitest::Test
  def test_version_matches_the_core
    assert_equal Boto::VERSION, Boto::ManagementUi::VERSION
  end
end
