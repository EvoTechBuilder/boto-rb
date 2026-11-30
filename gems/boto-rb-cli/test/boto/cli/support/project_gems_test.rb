# frozen_string_literal: true

require "test_helper"

class Boto::CLI::ProjectGemsTest < Minitest::Test
  def test_http_project_gets_security_data_and_the_driver_without_boto_versions
    lines = Boto::CLI::ProjectGems.new(http: true, driver: :postgres).lines

    assert_equal ['gem "boto-rb-security"', 'gem "boto-rb-data"', %(gem "pg", "~> 1.5")], lines
  end

  def test_library_gets_no_gems
    assert_empty Boto::CLI::ProjectGems.new(http: false, driver: :sqlite).lines
  end
end
