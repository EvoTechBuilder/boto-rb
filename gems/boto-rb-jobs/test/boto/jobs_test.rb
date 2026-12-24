# frozen_string_literal: true

require "test_helper"

class JobsTest < Minitest::Test
  def test_the_version_follows_the_core
    assert_equal Boto::VERSION, Boto::Jobs::VERSION
  end
end
