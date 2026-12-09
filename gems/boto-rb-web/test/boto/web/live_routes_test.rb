# frozen_string_literal: true

require "test_helper"

# The channels of a live stream and the frame of each message: a child's channel names the paths it refreshes.
class Boto::Web::LiveRoutesTest < Minitest::Test
  CHILD = ["boto-stock-badge:0"].freeze
  Message = Struct.new(:channel)

  def test_a_view_channel_keeps_the_frame_of_the_view
    routes = build(["product:1"], [])

    assert_equal ["product:1"], routes.channels
    assert_equal({ channel: "product:1" }, frame(routes, "product:1"))
  end

  def test_a_child_channel_names_the_path_of_the_child
    routes = build([], [[CHILD, ["stock:1"]]])

    assert_equal ["stock:1"], routes.channels
    assert_equal({ channel: "stock:1", paths: [CHILD] }, frame(routes, "stock:1"))
  end

  def test_a_channel_shared_by_the_view_and_a_child_names_both
    routes = build(["stock:1"], [[CHILD, ["stock:1"]]])

    assert_equal({ channel: "stock:1", paths: [[], CHILD] }, frame(routes, "stock:1"))
  end

  def test_each_channel_is_listed_once_with_each_path_once
    routes = build(["product:1", "product:1"], [[CHILD, ["stock:1", "stock:1"]], [CHILD, ["stock:1"]]])

    assert_equal ["product:1", "stock:1"], routes.channels
    assert_equal({ channel: "stock:1", paths: [CHILD] }, frame(routes, "stock:1"))
  end

  def test_a_child_without_channels_adds_none
    assert_empty build([], [[CHILD, []]]).channels
  end

  private

  def build(view_channels, children) = Boto::Web::LiveRoutes.build(view_channels, children)

  def frame(routes, channel) = routes.frame.call(Message.new(channel))
end
