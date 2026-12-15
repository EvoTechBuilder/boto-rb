# frozen_string_literal: true

require "test_helper"

class Boto::CLI::ProjectGemsTest < Minitest::Test
  def test_http_project_gets_security_data_and_the_driver_without_boto_versions
    lines = Boto::CLI::Gemfiles::ProjectGems.new(http: true, driver: :postgres).lines

    assert_equal ['gem "boto-rb-security"', 'gem "boto-rb-data"', %(gem "pg", "~> 1.5")], lines
  end

  def test_template_from_a_gem_comes_first
    lines = Boto::CLI::Gemfiles::ProjectGems.new(http: true, driver: :sqlite, template_gem: "boto-rb-gateway").lines

    assert_equal 'gem "boto-rb-gateway"', lines.first
  end

  def test_library_template_from_a_gem_gets_only_that_gem
    assert_equal ['gem "boto-template-shared"'],
                 Boto::CLI::Gemfiles::ProjectGems.new(http: false, driver: :sqlite,
                                                      template_gem: "boto-template-shared").lines
  end

  def test_frontend_gets_the_telemetry_gem_and_nothing_else
    assert_equal ['gem "boto-rb-telemetry"'],
                 Boto::CLI::Gemfiles::ProjectGems.new(http: false, driver: :sqlite, frontend: true).lines
  end

  def test_web_gets_the_web_gem_before_the_security_gems
    assert_equal ['gem "boto-rb-web"', 'gem "boto-rb-security"', 'gem "boto-rb-data"', 'gem "sqlite3", "~> 2.0"'],
                 Boto::CLI::Gemfiles::ProjectGems.new(http: true, driver: :sqlite, web: true).lines
  end

  def test_tailwind_css_adds_the_binary_gem
    assert_includes Boto::CLI::Gemfiles::ProjectGems.new(http: true, driver: :sqlite, web: true, css: "tailwind").lines,
                    'gem "tailwindcss-ruby", "~> 4.0"'
  end

  def test_without_css_no_tailwind_gem
    refute_includes Boto::CLI::Gemfiles::ProjectGems.new(http: true, driver: :sqlite, web: true).lines.join, "tailwind"
  end

  def test_library_gets_no_gems
    assert_empty Boto::CLI::Gemfiles::ProjectGems.new(http: false, driver: :sqlite).lines
  end
end
