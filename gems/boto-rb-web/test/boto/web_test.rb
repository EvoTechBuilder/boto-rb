# frozen_string_literal: true

require "test_helper"

class WebTest < Minitest::Test
  def test_version_matches_the_core
    assert_equal Boto::VERSION, Boto::Web::VERSION
  end
end
