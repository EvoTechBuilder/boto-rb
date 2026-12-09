# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"
require "support/web_app_helpers"
require "support/app/endpoints/counter"
require "support/app/views/counter"
require "support/app_layout"

# The route the telemetry reads once a request ran through the real app: the page's route, then the action's label.
class Boto::Web::AppRouteLabelsTest < Minitest::Test
  include WebAppHelpers

  def test_a_page_request_keeps_the_route_of_the_page
    app, seen = observed(build_app)

    page(app, "/counter", bearer)

    assert_equal ["/counter"], seen
  end

  def test_an_action_is_named_by_its_label
    app, seen = observed(build_app)

    post_envelope(app, action_envelope(counter_token, "bump", "by" => 2), bearer)

    assert_equal ["/_boto/web/views/counter#bump"], seen
  end

  def test_a_request_the_snapshot_refuses_stays_on_the_raw_route
    app, seen = observed(build_app)
    tampered = counter_token[0..-2] + (counter_token[-1] == "A" ? "B" : "A")

    post_envelope(app, action_envelope(tampered, "bump", "by" => 2), bearer)

    assert_equal ["/_boto/web"], seen
  end

  private

  # The app as the telemetry sees it: each response is paired with the route left in the env once the app ran.
  def observed(app)
    seen = []
    wrapper = ->(env) { app.call(env).tap { seen << env[Boto::App::ROUTE_KEY] } }
    [wrapper, seen]
  end

  def counter_token = app_snapshot.dump(build_view(WebAppProject::Views::Counter))
end
