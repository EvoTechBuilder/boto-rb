# frozen_string_literal: true

require "test_helper"
require "json"
require "time"
require "rack/head"
require "rack/mock"
require_relative "monitor/batch_fixture"
require_relative "../../support/panel_fakes"

module Boto
  module ManagementUi
    class PanelTest < Minitest::Test
      def teardown = PanelFakes.stop_started

      def test_html_page_is_served_with_no_store
        response = mock.get("/_boto")

        assert_equal 200, response.status
        assert_equal "text/html; charset=utf-8", response.headers["content-type"]
        assert_equal "no-store", response.headers["cache-control"]
        assert_includes response.body, "Boto"
      end

      def test_json_has_the_same_services
        data = JSON.parse(mock.get("/_boto/services.json").body)

        assert_equal %w[catalogo pedidos], data["services"].map { |service| service["name"] }
      end

      def test_stylesheet_is_served_as_css
        response = mock.get("/_boto/panel.css")

        assert_equal 200, response.status
        assert_equal "text/css; charset=utf-8", response.headers["content-type"]
        assert_includes response.body, ".topbar"
      end

      def test_stylesheet_wraps_long_sql_and_styles_the_parent_reason
        body = mock.get("/_boto/panel.css").body

        assert_includes body, ".monitor table .sql { white-space: normal; overflow-wrap: anywhere; }"
        assert_includes body, ".badge--parent"
      end

      def test_panel_at_the_root_links_its_assets_and_monitor_without_a_prefix
        request = Rack::MockRequest.new(panel(monitor_api: -> { echo_api }, base: ""))

        response = request.get("/")

        assert_equal 200, response.status
        assert_includes response.body, %(href="/panel.css")
        assert_includes response.body, %(data-base="/monitor")
        assert_equal 200, request.get("/monitor/services.json").status
      end

      def test_unknown_path_under_panel_is_not_found
        assert_equal 404, mock.get("/_boto/x").status
      end

      def test_post_is_not_allowed_with_allow_header
        response = mock.post("/_boto")

        assert_equal 405, response.status
        assert_equal "GET, HEAD", response.headers["allow"]
      end

      def test_head_is_answered_without_a_body
        response = mock.head("/_boto")

        assert_equal 200, response.status
        assert_empty response.body
      end

      def test_script_name_reaches_the_links
        response = mock.get("/_boto", "SCRIPT_NAME" => "/gw")

        assert_includes response.body, "href=\"/gw/_boto/services.json\""
      end

      def test_both_tabs_are_rendered_and_the_gateway_is_named_only_gateway
        html = mock(namespace: PanelFakes::Borda).get("/_boto").body

        assert_includes html, "data-main=\"services\""
        assert_includes html, "data-main=\"monitor\""
        assert_includes html, "<span class=\"gateway-name\">gateway</span>"
        refute_includes html, "borda"
      end

      def test_development_source_strip_says_the_data_is_in_memory
        assert_includes mock.get("/_boto").body, "em memória"
      end

      def test_monitor_script_is_linked_and_served_like_the_stylesheet
        assert_includes mock.get("/_boto").body, "src=\"/_boto/monitor.js\""

        response = mock.get("/_boto/monitor.js")

        assert_equal 200, response.status
        assert_equal "text/javascript; charset=utf-8", response.headers["content-type"]
        assert_includes response.body, "monitor-view"
      end

      def test_monitor_services_json_is_answered_through_the_panel
        app = gateway_app
        deliver_recent_batch

        response = Rack::MockRequest.new(app).get("/_boto/monitor/services.json")

        assert_equal 200, response.status
        assert_equal "application/json", response.headers["content-type"]
        assert_equal %w[pedidos], JSON.parse(response.body)["services"].map { |service| service["name"] }
      end

      def test_monitor_n_plus_ones_json_is_answered_through_the_panel
        app = gateway_app
        now = Time.now
        # Stamped from now: the panel answers only the last period, so a fixed time would pass for an hour only.
        n_plus_one = Boto::ManagementUi::Monitor::BatchFixture.n_plus_one("first_at" => (now - 50).utc.iso8601,
                                                       "last_at" => (now - 5).utc.iso8601)
        batch = recent_batch(now).merge("n_plus_ones" => [n_plus_one])
        InProcessReceiver.new(store: store).ingest(batch, received_at: now)

        response = Rack::MockRequest.new(app).get("/_boto/monitor/services/pedidos/n_plus_ones.json")

        assert_equal 200, response.status
        assert_equal "application/json", response.headers["content-type"]
        groups = JSON.parse(response.body)["n_plus_ones"]
        assert_equal ["SELECT * FROM products WHERE id = ?"], groups.map { |group| group["sql"] }
      end

      def test_monitor_script_has_the_n_plus_one_tab_and_the_http_span_colour
        script = mock.get("/_boto/monitor.js").body
        stylesheet = mock.get("/_boto/panel.css").body

        assert_includes script, "n_plus_ones.json"
        assert_includes stylesheet, ".span__bar--http"
        assert_includes stylesheet, ".badge--n1"
      end

      def test_monitor_streams_json_is_answered_through_the_panel
        app = gateway_app
        now = Time.now
        batch = recent_batch(now).merge("streams" => Boto::ManagementUi::Monitor::BatchFixture.streams)
        InProcessReceiver.new(store: store).ingest(batch, received_at: now)

        response = Rack::MockRequest.new(app).get("/_boto/monitor/services/pedidos/streams.json")

        assert_equal 200, response.status
        streams = JSON.parse(response.body)
        assert_equal [2, ["/ticks"]], [streams["open"], streams["routes"].map { |route| route["route"] }]
      end

      def test_monitor_script_has_the_streams_section_and_the_route_badge
        script = mock.get("/_boto/monitor.js").body
        stylesheet = mock.get("/_boto/panel.css").body

        assert_includes script, "streams.json"
        assert_includes script, "streamsSection"
        assert_includes stylesheet, ".badge--stream"
      end

      def test_stylesheet_has_the_spa_classes_of_the_design
        stylesheet = mock.get("/_boto/panel.css").body

        selectors = %w[.vital--good .vital--warn .vital--poor .info__btn .info__tip .legend .chip .split
                       .split\ .svc .split\ .net .span__bar--browser .span__svc .badge--spa .callout .stat__value--warn]
        selectors.each do |selector|
          assert_includes stylesheet, selector
        end
      end

      def test_monitor_script_reads_the_spa_views_and_labels_the_tips
        script = mock.get("/_boto/monitor.js").body

        %w[pages.json browser_errors.json browser_calls.json aria-describedby role:].each do |text|
          assert_includes script, text
        end
        assert_includes script, "\"tooltip\""
      end

      def test_monitor_without_data_answers_empty_lists
        request = Rack::MockRequest.new(gateway_app)

        assert_equal [], JSON.parse(request.get("/_boto/monitor/services.json").body)["services"]
        solution = JSON.parse(request.get("/_boto/monitor/solution.json").body)

        assert_equal 0, solution["services"]
        assert_equal 0, solution["requests"]
      end

      def test_frontend_is_listed_as_vite_without_routes_and_not_counted_as_service
        request = Rack::MockRequest.new(gateway_app(frontends: { "painel" => "http://127.0.0.1:1" }))
        frontend = JSON.parse(request.get("/_boto/services.json").body)["services"].last
        html = request.get("/_boto").body

        assert_equal ["painel", "frontend", "/painel", []],
                     [frontend["name"], frontend["kind"], frontend["prefix"], frontend["routes"]]
        assert_includes html, "<span class=\"muted\">vite</span>"
        assert_includes html, "<div class=\"stat__value\">2</div>"
      end

      def test_monitor_root_without_a_resource_is_not_found
        assert_equal 404, mock.get("/_boto/monitor").status
      end

      def test_monitor_requests_reach_the_api_with_relative_path_and_script_name
        request = Rack::MockRequest.new(panel(monitor_api: -> { echo_api }))
        response = request.get("/_boto/monitor/services/pedidos/routes.json", "SCRIPT_NAME" => "/gw")

        assert_equal "/gw/_boto/monitor|/services/pedidos/routes.json", response.body
      end

      def test_monitor_api_is_built_only_when_the_monitor_is_requested
        built = 0
        monitor_api = lambda do
          built += 1
          echo_api
        end
        request = Rack::MockRequest.new(panel(monitor_api: monitor_api))

        request.get("/_boto")
        assert_equal 0, built

        request.get("/_boto/monitor/services.json")
        assert_equal 1, built
      end

      def test_monitor_script_is_one_iife_with_a_piece_of_every_file
        script = mock.get("/_boto/monitor.js").body

        assert script.start_with?("// Behaviour of the /_boto panel")
        assert_includes script, "(function () {\n  \"use strict\";\n\n"
        assert script.end_with?("  refresh();\n})();\n")
        %w[DEFAULT_PERIOD function\ append function\ fmt function\ load function\ openSolution
           function\ routesPane function\ tracesPane function\ runtimePane function\ pagesPane
           function\ chartConfig function\ showMainTab].each do |marker|
          assert_includes script, marker
        end
      end

      def test_stylesheet_is_one_file_with_a_selector_of_every_part
        stylesheet = mock.get("/_boto/panel.css").body

        [".panel", "body {", ".service-head", ".monitor", ".table-wrap", ".verb", ".trace", ".error-row",
         ".stat__value--warn"].each do |selector|
          assert_includes stylesheet, selector
        end
      end

      def test_every_listed_part_exists_on_disk
        assets = Panel::ASSETS_DIR
        scripts = Panel::SCRIPT_PARTS.map { |part| File.join(assets, "monitor", "#{part}.js") }
        styles = Panel::STYLESHEET_PARTS.map { |part| File.join(assets, "panel", "#{part}.css") }

        assert (scripts + styles).all? { |path| File.file?(path) }
      end

      private

      def mock(namespace: PanelFakes::Gateway)
        Rack::MockRequest.new(gateway_app(namespace: namespace))
      end

      # The panel alone, as the gateway plugin mounts it in development, over the store of this test. Rack::Head
      # stands for the HEAD handling the app gives the panel.
      def gateway_app(namespace: PanelFakes::Gateway, frontends: {})
        services = { "catalogo" => PanelFakes.catalogo_app, "pedidos" => PanelFakes.pedidos_app }
        gateway = PanelFakes.gateway_app(services: services, namespace: namespace, frontends: frontends)
        Rack::Head.new(Boto::ManagementUi::Panel.new(gateway: gateway, mounts: PanelFakes.mounts(services:, frontends:),
                                                     env_name: "development", monitor_api: -> { monitor_api }))
      end

      def panel(monitor_api:, base: Boto::ManagementUi::Panel::PATH)
        gateway = PanelFakes.gateway_app(services: {})
        Boto::ManagementUi::Panel.new(gateway: gateway, mounts: PanelFakes.mounts(services: {}),
                                      env_name: "development", monitor_api: monitor_api, base: base)
      end

      # Answers with the SCRIPT_NAME and PATH_INFO it received, so a test can check how the panel rewrote them.
      def echo_api
        ->(env) { [200, {}, ["#{env["SCRIPT_NAME"]}|#{env["PATH_INFO"]}"]] }
      end

      def deliver_recent_batch(now = Time.now)
        InProcessReceiver.new(store: store).ingest(recent_batch(now), received_at: now)
      end

      # The store the batches of this test go to and the monitor api reads from.
      def store = @store ||= Boto::ManagementUi::Monitor::MemoryStore.new

      def monitor_api
        Boto::ManagementUi::Monitor::Api.new(queries: Boto::ManagementUi::Monitor::Queries.new(store: store))
      end

      # Data inside the last hour, so the queries of the panel see it.
      def recent_batch(now)
        stamp = ->(seconds_ago) { (now - seconds_ago).utc.iso8601 }
        batch = Boto::ManagementUi::Monitor::BatchFixture
        batch.batch("from" => stamp.(30), "to" => stamp.(20), "started_at" => stamp.(60),
                    "errors" => [batch.error("first_at" => stamp.(50), "last_at" => stamp.(5))],
                    "traces" => [batch.trace("started_at" => stamp.(10))])
      end
    end
  end
end
