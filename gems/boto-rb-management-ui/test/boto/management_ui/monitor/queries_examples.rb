# frozen_string_literal: true

require_relative "batch_fixture"
require_relative "store_examples"

module Boto
  module ManagementUi
    module Monitor
      # What the panel queries must answer the same on every store. A test class includes it and sets @store and
      # @clock in setup. The scenario: pedidos has two instances at minute 14:00, catalogo has one.
      module QueriesExamples
        NOW = StoreExamples::NOW
        ISO_NOW = "2026-12-01T14:00:10Z"
        PEDIDOS_GET_COUNT = 120
        TRACE_ID = BatchFixture.trace["trace_id"]
        CALL_ID = "b7ad6b7169203331"

        def test_solution_sums_instances_and_services
          seed

          solution = queries.solution(period: "1h")
          assert_equal 310, solution["requests"]
          assert_in_delta 20 / 310.0, solution["error_rate"]
          assert_equal 9, solution["in_flight"]
          assert_equal [3, 2], [solution["instances"], solution["services"]]
          assert_equal ISO_NOW, solution["last_batch_at"]
          assert_nil solution["batches"]
        end

        def test_service_latency_comes_from_the_summed_buckets
          seed

          card = service_card("pedidos")
          assert_equal 260, card["requests"]
          assert_in_delta 20 / 260.0, card["error_rate"]
          assert_in_delta 0.0115, card["latency"]["p50"], 1e-9
          assert_in_delta 0.0475, card["latency"]["p95"], 1e-9
          assert_in_delta 0.0925, card["latency"]["p99"], 1e-9
        end

        def test_an_expired_instance_leaves_the_live_count
          ingest("instance" => "pedidos-1")
          ingest_at({ "instance" => "pedidos-2" }, NOW + 200)
          @clock.now = NOW + 200

          assert_equal 1, service_card("pedidos")["instances"]
          assert_equal ["pedidos-2"], queries.runtime(service: "pedidos")["instances"].map { |info| info["instance"] }
        end

        def test_cpu_is_cores_and_container_memory_counts_once_per_instance
          seed

          card = service_card("pedidos")
          assert_in_delta 13.6 / 60, card["cpu"], 1e-9
          assert_in_delta(2.0, card["cpu_limit"])
          assert_equal 862_000_000, card["memory"]
          assert_equal 2 * 1_073_741_824, card["memory_limit"]
        end

        def test_memory_is_summed_per_process_without_cgroup
          runtime = BatchFixture.runtime("memory_source" => "proc", "memory" => 100, "memory_limit" => nil,
                                         "cpu_limit" => nil)
          ingest("process" => 1, "runtime" => runtime)
          ingest("process" => 2, "runtime" => runtime)

          card = service_card("pedidos")
          assert_equal 200, card["memory"]
          assert_nil card["memory_limit"]
        end

        def test_container_memory_is_not_doubled_by_its_processes
          ingest("process" => 1)
          ingest("process" => 2)

          assert_equal 431_000_000, service_card("pedidos")["memory"]
        end

        def test_gc_per_minute_is_the_collections_of_the_last_complete_minute
          ingest("runtime" => BatchFixture.runtime("gc_count" => 41))
          ingest_at({ "to" => "2026-12-01T14:01:10Z", "runtime" => BatchFixture.runtime("gc_count" => 5) }, NOW + 60)
          @clock.now = NOW + 60

          assert_equal 41, queries.runtime(service: "pedidos")["instances"].first["gc_per_minute"]
        end

        def test_runtime_counts_workers_and_reports_the_pool
          ingest("process" => 1)
          ingest("process" => 2)

          instance = queries.runtime(service: "pedidos")["instances"].first
          assert_equal [2, 3, "2026-12-01T12:00:00Z", ISO_NOW],
                       [instance["workers"], instance["in_flight"], instance["started_at"], instance["last_batch_at"]]
          assert_equal({ "size" => 20, "in_use" => 8 }, instance["pool"])
        end

        def test_routes_group_by_verb_and_route_and_the_no_route_row_comes_last
          ingest("routes" => [BatchFixture.route, BatchFixture.route("route" => nil, "status" => 404, "count" => 5)])

          routes = queries.routes(service: "pedidos", period: "1h")["routes"]
          assert_equal [["GET", "/orders/:id"], [nil, nil]], routes.map { |route| [route["verb"], route["route"]] }
          assert_equal [PEDIDOS_GET_COUNT, 5], routes.map { |route| route["requests"] }
          assert_in_delta 2.0, routes.first["requests_per_minute"]
        end

        def test_spark_ends_with_the_current_minute
          seed

          spark = queries.routes(service: "pedidos", period: "1h")["routes"].first["spark"]
          assert_equal [15, 0], [spark.size, spark.first]
          assert_equal 2 * PEDIDOS_GET_COUNT, spark.last
        end

        def test_charts_have_one_point_per_minute_in_the_hour
          seed

          charts = queries.charts(service: "pedidos", period: "1h")
          point = charts["requests"].find { |item| item["at"] == "2026-12-01T14:00:00Z" }
          assert_equal 60, charts["requests"].size
          assert_in_delta 260 / 60.0, point["per_second"]
          assert_in_delta 20 / 60.0, point["errors_per_second"]
          assert_in_delta 13.6 / 60, charts["cpu"].find { |item| item["at"] == "2026-12-01T14:00:00Z" }["usage"]
        end

        def test_longer_periods_keep_the_charts_within_the_point_limit
          seed

          assert_operator queries.charts(service: "pedidos", period: "24h")["requests"].size, :<=, Period::MAX_POINTS
          assert_operator queries.charts(service: "pedidos", period: "7d")["requests"].size, :<=, Period::MAX_POINTS
        end

        def test_errors_keep_the_ones_seen_in_the_period
          ingest("errors" => [BatchFixture.error])

          assert_equal 1, queries.errors(service: "pedidos", period: "15m")["errors"].size
          @clock.now = NOW + 7_200
          assert_empty queries.errors(service: "pedidos", period: "1h")["errors"]
        end

        def test_traces_come_without_spans_and_one_trace_comes_with_them
          seed
          trace_id = BatchFixture.trace["trace_id"]

          listed = queries.traces(service: "pedidos")["traces"].first
          assert_equal "slow", listed["reason"]
          refute listed.key?("spans")
          assert_equal 2, queries.trace(service: "pedidos", trace_id: trace_id)["spans"].size
          assert_nil queries.trace(service: "pedidos", trace_id: "f" * 32)
        end

        def test_n_plus_ones_list_the_groups_of_the_service
          ingest("n_plus_ones" => [BatchFixture.n_plus_one])

          groups = queries.n_plus_ones(service: "pedidos", period: "1h")["n_plus_ones"]
          assert_equal [1, "GET", "/orders/:id"], [groups.size, groups.first["verb"], groups.first["route"]]
        end

        def test_n_plus_ones_keep_the_groups_seen_in_the_period
          ingest("n_plus_ones" => [BatchFixture.n_plus_one("last_at" => "2026-12-01T13:30:00Z")])

          assert_empty queries.n_plus_ones(service: "pedidos", period: "15m")["n_plus_ones"]
          assert_equal 1, queries.n_plus_ones(service: "pedidos", period: "1h")["n_plus_ones"].size
        end

        def test_routes_flag_the_route_with_an_n_plus_one_in_the_period
          post = BatchFixture.route("verb" => "POST", "route" => "/orders", "count" => 10)
          ingest("routes" => [BatchFixture.route, post],
                 "n_plus_ones" => [BatchFixture.n_plus_one])

          routes = queries.routes(service: "pedidos", period: "1h")["routes"]
          assert_equal [["GET", "/orders/:id", true], ["POST", "/orders", false]],
                       routes.map { |route| [route["verb"], route["route"], route["n_plus_one"]] }
        end

        def test_an_n_plus_one_flags_the_route_only_inside_the_period
          ingest("n_plus_ones" => [BatchFixture.n_plus_one("last_at" => "2026-12-01T13:30:00Z")])

          assert_equal [false], n_plus_one_flags("15m")
          assert_equal [true], n_plus_one_flags("1h")
        end

        def test_a_trace_has_the_traces_of_the_services_its_http_spans_called
          ingest("traces" => [BatchFixture.trace("trace_id" => TRACE_ID, "spans" => [http_span(CALL_ID)])])
          ingest("service" => "catalogo", "instance" => "catalogo-1",
                 "traces" => [BatchFixture.trace("trace_id" => TRACE_ID, "parent_id" => CALL_ID)])

          trace = queries.trace(service: "pedidos", trace_id: TRACE_ID)
          assert_equal ["pedidos", ["catalogo"]], [trace["service"], trace["children"].map { |child| child["service"] }]
          assert_empty trace["children"].first["children"]
        end

        def test_children_stop_at_five_levels
          (0..6).each { |number| ingest_chain_link(number) }

          trace = queries.trace(service: "svc0", trace_id: TRACE_ID)
          assert_equal 5, chain_depth(trace)
          assert_equal "svc5", deepest_service(trace)
        end

        def test_pages_sum_the_views_and_the_vitals_of_each_route
          ingest_browser("pages" => [BatchFixture.page("metric" => "views", "count" => 60), BatchFixture.page],
                         "browser_errors" => [BatchFixture.browser_error])

          page = queries.pages(service: "painel", period: "1h")
          route = page["routes"].first
          assert_equal [60, "/pedidos/:id", "good"], [route["views"], route["route"], route["vitals"]["LCP"]["rating"]]
          assert_in_delta 280.0, route["vitals"]["LCP"]["p75"], 1e-9
          assert_in_delta 0.05, page["summary"]["error_rate"], 1e-9
          assert_equal 60, page["charts"]["views"].size
        end

        def test_browser_errors_list_the_js_errors_with_their_browsers_by_count
          ingest_browser("browser_errors" => [BatchFixture.browser_error("browsers" => { "Safari 18" => 1,
                                                                                         "Chrome 131" => 2 })])

          errors = queries.browser_errors(service: "painel", period: "1h")["errors"]
          assert_equal 1, errors.size
          assert_equal ["Chrome 131", "Safari 18"], errors.first["browsers"].keys
          assert_equal "/pedidos/:id", errors.first["route"]
        end

        def test_browser_calls_have_the_calls_the_failures_and_no_service_p95_yet
          ingest_browser("browser_calls" => [BatchFixture.browser_call,
                                             BatchFixture.browser_call("status" => 500, "count" => 3)])

          call = queries.browser_calls(service: "painel", period: "1h")["browser_calls"].first
          assert_equal [15, "pedidos", "ordersShow"], [call["calls"], call["ref"], call["operation"]]
          assert_in_delta 0.2, call["error_rate"], 1e-9
          assert_nil call["service_p95"]
        end

        def test_a_service_with_browser_pages_is_a_spa
          ingest_browser("pages" => [BatchFixture.page])
          ingest

          assert_equal %w[spa service], [service_card("painel")["kind"], service_card("pedidos")["kind"]]
        end

        def test_a_browser_trace_has_the_service_trace_under_its_fetch_span
          ingest_browser("traces" => [BatchFixture.trace("trace_id" => TRACE_ID, "parent_id" => nil,
                                                         "spans" => [browser_span, fetch_span])])
          ingest("traces" => [BatchFixture.trace("trace_id" => TRACE_ID, "parent_id" => CALL_ID)])

          trace = queries.trace(service: "painel", trace_id: TRACE_ID)
          assert_equal ["pedidos"], trace["children"].map { |child| child["service"] }
        end

        def test_an_invalid_period_is_an_argument_error
          assert_raises(ArgumentError) { queries.solution(period: "2h") }
        end

        private

        def queries
          Queries.new(store: @store, clock: @clock)
        end

        def n_plus_one_flags(period)
          queries.routes(service: "pedidos", period: period)["routes"].map { |route| route["n_plus_one"] }
        end

        # Service svcN calls svcN+1 through the http span CALL_IDS[N]; each service has one trace of the same id.
        def ingest_chain_link(number)
          parent = number.zero? ? BatchFixture.trace["parent_id"] : call_id(number - 1)
          ingest("service" => "svc#{number}", "instance" => "svc#{number}-1",
                 "traces" => [BatchFixture.trace("trace_id" => TRACE_ID, "parent_id" => parent,
                                                 "spans" => [http_span(call_id(number))])])
        end

        def call_id(number)
          format("%016x", number + 1)
        end

        def ingest_browser(changes = {})
          ingest({ "service" => "painel", "instance" => "painel-1" }.merge(changes))
        end

        def browser_span
          { "kind" => "browser", "name" => "/pedidos/:id", "start" => 0.0, "duration" => 1.2 }
        end

        def fetch_span
          { "kind" => "fetch", "name" => "GET pedidos/orders/:id 200", "start" => 0.01, "duration" => 0.5,
            "id" => CALL_ID }
        end

        def http_span(id)
          { "kind" => "http", "name" => "GET catalogo:3000/products/:id 200", "start" => 0.02, "duration" => 0.031,
            "id" => id }
        end

        def chain_depth(node)
          node["children"].empty? ? 0 : 1 + chain_depth(node["children"].first)
        end

        def deepest_service(node)
          node["children"].empty? ? node["service"] : deepest_service(node["children"].first)
        end

        def service_card(name)
          queries.services(period: "1h")["services"].find { |service| service["name"] == name }
        end

        def seed
          ingest("instance" => "pedidos-1", "routes" => pedidos_routes)
          ingest("instance" => "pedidos-2", "routes" => pedidos_routes)
          ingest("service" => "catalogo", "instance" => "catalogo-1",
                 "routes" => [BatchFixture.route("count" => 50, "sum" => 0.5)])
        end

        def pedidos_routes
          [BatchFixture.route,
           BatchFixture.route("verb" => "POST", "route" => "/orders", "status" => 500, "count" => 10, "sum" => 0.5,
                              "buckets" => [10] + ([0] * 14))]
        end

        def ingest(changes = {})
          ingest_at(changes, NOW)
        end

        def ingest_at(changes, received_at)
          @store.ingest(BatchSchema.validate(BatchFixture.batch(changes)), received_at: received_at)
        end
      end
    end
  end
end
