# frozen_string_literal: true

require "test_helper"
require "boto/web"
require "support/web_warnings_helpers"

class Boto::CLI::Warnings::IgnoredAttributeTest < Minitest::Test
  include WebWarningsHelpers

  FILES = {
    "components/ignored_badge.rb" => <<~RUBY,
      class WebWarningsIgnoredBadge < Boto::Component
        selector "boto-ignored-badge"
        prop :tone, String
      end
    RUBY
    "views/_components/ignored_badge.html.erb" => "<b><%= tone %></b>\n",
    "components/ignored_host.rb" => <<~RUBY,
      class WebWarningsIgnoredHost < Boto::Component
        selector "boto-ignored-host"
      end
    RUBY
    "views/_components/ignored_host.html.erb" =>
      %(<p>ok</p>\n<boto-ignored-badge tone="red" class="mt-4"></boto-ignored-badge>\n)
  }.freeze

  def test_an_attribute_that_is_not_a_prop_is_pointed_out_with_its_file_and_line
    warnings = with_web_project(FILES) do |layout, dir|
      %w[badge host].each { load File.join(dir, "components/ignored_#{it}.rb") }
      registry = Boto::Web::Registry.new(components: [WebWarningsIgnoredBadge, WebWarningsIgnoredHost],
                                         locator: Boto::Web::TemplateLocator.new(layout))
      Boto::CLI::Warnings::IgnoredAttribute.new(project: PROJECT, dir:, registry:, helper_names: []).warnings
    end

    assert_equal 1, warnings.size
    assert_includes warnings.first, "painel: views/_components/ignored_host.html.erb:2 " \
                                    "<boto-ignored-badge> ignores class"
  end
end
