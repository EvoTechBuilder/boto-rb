# frozen_string_literal: true

require "test_helper"
require "support/web_warnings_helpers"

class Boto::CLI::Warnings::ViewPubSubTest < Minitest::Test
  include WebWarningsHelpers

  LIVE_VIEW = "class Painel::Views::Orders::Show < Boto::View\n  subscribe do\n  end\nend\n"
  WITHOUT_PUB_SUB = Configuration.new([])
  WITH_PUB_SUB = Configuration.new([:pubsub])

  def test_a_view_that_subscribes_without_pubsub_is_pointed_out_with_its_file
    warnings = warnings_for({ "views/orders/show.rb" => LIVE_VIEW }, WITHOUT_PUB_SUB)

    assert_equal 1, warnings.size
    assert_includes warnings.first, "painel: views/orders/show.rb subscribes to events"
    assert_includes warnings.first, "plugin.use :pubsub"
  end

  def test_a_view_that_subscribes_with_pubsub_is_not_pointed_out
    assert_empty warnings_for({ "views/orders/show.rb" => LIVE_VIEW }, WITH_PUB_SUB)
  end

  def test_an_unreadable_configuration_is_not_pointed_out
    assert_empty warnings_for({ "views/orders/show.rb" => LIVE_VIEW }, nil)
  end

  def test_a_component_that_subscribes_without_pubsub_is_pointed_out
    component = "class Cart < Boto::Component\n  subscribe do\n  end\nend\n"

    assert_equal 1, warnings_for({ "components/cart.rb" => component }, WITHOUT_PUB_SUB).size
  end

  private

  def warnings_for(files, configuration)
    with_web_project(files) do |layout, dir|
      source = Boto::CLI::Warnings::ViewSource.new(layout, dir: dir)
      Boto::CLI::Warnings::ViewPubSub.new(project: PROJECT, source: source, configuration: configuration).warnings
    end
  end
end
