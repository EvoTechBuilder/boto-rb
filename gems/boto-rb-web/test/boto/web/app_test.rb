# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"
require "json"
require "support/web_app_helpers"
require "support/app/endpoints/counter"
require "support/app/views/counter"
require "support/app/endpoints/open"
require "support/app/views/open"
require "support/app/endpoints/ticket"
require "support/app/views/ticket"
require "support/app/endpoints/label"
require "support/app/views/label"
require "support/app/components/badge"
require "support/conflict/ticket"
require "support/app_layout"

# Views inside a real Boto::App: each view runs the pipeline of an endpoint, and /_boto/web runs the view's pipeline.
class Boto::Web::AppTest < Minitest::Test
  include WebAppHelpers

  def test_page_renders_the_view_in_the_html_layout_through_the_project_pipeline
    response = page(build_app, "/counter", bearer)

    assert_equal 200, response.status
    assert_equal "text/html; charset=utf-8", response.headers["content-type"]
    assert_includes response.body, "<!DOCTYPE html>"
    assert_includes response.body, 'src="/boto-web/boot.js"'
    assert_includes response.body, '<boto-view data-component="WebAppProject::Views::Counter"'
    assert_includes response.body, "<p>Count: 0</p>"
  end

  def test_a_view_reads_its_param_in_the_template
    response = page(build_app, "/labels/7", bearer)

    assert_equal 200, response.status
    assert_includes response.body, "<p>7</p>"
  end

  def test_page_without_a_token_is_refused_by_the_view_auth
    assert_equal 401, page(build_app, "/counter").status
  end

  def test_authorize_of_the_view_refuses_the_page_with_403
    assert_equal 403, page(build_app, "/tickets/20", bearer).status
    assert_equal 200, page(build_app, "/tickets/3", bearer).status
  end

  def test_action_runs_through_the_view_pipeline_and_answers_the_snapshot_state
    app = build_app
    response = post_envelope(app, action_envelope(counter_token, "bump", "by" => 2), bearer)

    assert_equal 200, response.status
    assert_equal "application/json", response.headers["content-type"]
    assert_equal({ "count" => 2 }, JSON.parse(response.body).fetch("states"))
  end

  def test_authorize_of_the_view_refuses_its_action_with_the_signed_params
    app = build_app
    refused = self.class.snapshot.dump(build_view(WebAppProject::Views::Ticket, id: 20))
    allowed = self.class.snapshot.dump(build_view(WebAppProject::Views::Ticket, id: 3))

    assert_equal 403, post_envelope(app, action_envelope(refused, "touch"), bearer).status
    assert_equal 200, post_envelope(app, action_envelope(allowed, "touch"), bearer).status
  end

  def test_action_without_a_token_is_refused_before_the_action_runs
    response = post_envelope(build_app, action_envelope(counter_token, "bump", "by" => 2))

    assert_equal 401, response.status
  end

  def test_skip_auth_of_the_view_applies_to_its_page_and_its_actions
    app = build_app
    token = Boto::Web::AppTest.snapshot.dump(build_view(WebAppProject::Views::Open))

    assert_equal 200, page(app, "/open").status
    assert_equal 200, post_envelope(app, action_envelope(token, "ping")).status
  end

  def test_csrf_of_the_project_asks_the_action_for_the_header_the_page_showed
    app = build_app(plugins: csrf_plugins)
    page = page(app, "/counter", bearer)
    cookie = page.headers["set-cookie"].to_s.split("\n").first.split("; ", 2).first
    token = page.body[/name="csrf-token" content="([^"]+)"/, 1]
    headers = bearer.merge("HTTP_COOKIE" => cookie)

    assert_equal 403, post_envelope(app, action_envelope(counter_token, "bump", "by" => 1), headers).status
    assert_equal 200, post_envelope(app, action_envelope(counter_token, "bump", "by" => 1),
                                    headers.merge("HTTP_X_CSRF_TOKEN" => token)).status
  end

  def test_envelope_with_a_forged_snapshot_is_refused_as_invalid
    response = post_envelope(build_app, action_envelope("forged", "bump", "by" => 1), bearer)

    assert_equal 400, response.status
    assert_equal "invalid_snapshot", JSON.parse(response.body).fetch("reason")
  end

  def test_a_route_of_a_view_that_an_endpoint_already_answers_refuses_to_boot
    error = assert_raises(Boto::App::BootError) { build_app(namespace: WebConflictProject) }

    assert_includes error.message, "WebConflictProject::Ticket"
    assert_includes error.message, "WebConflictProject::Api::Ticket"
    assert_includes error.message, __FILE__
  end

  def self.snapshot
    Boto::Web::Snapshot.build(env: ENV_HASH, environment: "test", ttl: 3600)
  end

  private

  # The endpoint of a view on a route another endpoint already answers: the boot must name both classes.
  module WebConflictProject
    module Api
      class Ticket < Boto::Endpoint
        get "/tickets/:id"
        param :id, Integer

        def call(id:) = { id: id }
      end
    end

  end

  def csrf_plugins
    sessions = Boto::Plugins::Sessions.new(env_name: "test", env: ENV_HASH, secure: false)
    [sessions, Boto::Plugins::Csrf.new(env_name: "test"), auth]
  end

  def counter_token = Boto::Web::AppTest.snapshot.dump(build_view(WebAppProject::Views::Counter))
end
