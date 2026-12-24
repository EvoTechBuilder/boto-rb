# frozen_string_literal: true

require "test_helper"
require "json"
require "rack/mock_request"
require_relative "batch_fixture"
require_relative "store_examples"

module Boto
  module ManagementUi
    module Monitor
      class ApiTest < Minitest::Test
        TRACE_ID = BatchFixture.trace["trace_id"]

        def setup
          clock = StoreExamples::FakeClock.new(StoreExamples::NOW)
          store = MemoryStore.new(clock: clock)
          store.ingest(BatchSchema.validate(BatchFixture.batch), received_at: StoreExamples::NOW)
          @request = Rack::MockRequest.new(Api.new(queries: Queries.new(store: store, clock: clock)))
        end

        def test_solution_is_json_and_never_cached
          response = @request.get("/solution.json?period=1h")

          assert_equal 200, response.status
          assert_equal "application/json", response.headers["content-type"]
          assert_equal "no-store", response.headers["cache-control"]
          assert_equal 120, JSON.parse(response.body)["requests"]
        end

        def test_the_period_defaults_to_one_hour
          assert_equal 200, @request.get("/solution.json").status
        end

        def test_every_resource_answers_json
          [
            "/services.json", "/services/pedidos/routes.json", "/services/pedidos/charts.json?period=24h",
            "/services/pedidos/errors.json?period=7d", "/services/pedidos/traces.json",
            "/services/pedidos/runtime.json"
          ].each { |path| assert_equal 200, @request.get(path).status, path }
        end

        def test_the_browser_resources_answer_json_for_a_spa
          { "pages" => "summary", "browser_errors" => "errors", "browser_calls" => "browser_calls" }.each do |name, key|
            response = @request.get("/services/painel/#{name}.json?period=1h")

            assert_equal 200, response.status, name
            assert_equal "application/json", response.headers["content-type"], name
            assert_includes JSON.parse(response.body), key, name
          end
        end

        def test_a_trace_comes_by_id_and_an_unknown_one_is_404
          response = @request.get("/services/pedidos/traces/#{TRACE_ID}.json")

          assert_equal 200, response.status
          assert_equal 2, JSON.parse(response.body)["spans"].size
          assert_equal 404, @request.get("/services/pedidos/traces/#{'f' * 32}.json").status
          assert_equal 404, @request.get("/services/pedidos/traces/not-a-hex-id.json").status
        end

        def test_n_plus_ones_come_as_json
          response = @request.get("/services/pedidos/n_plus_ones.json")

          assert_equal 200, response.status
          assert_equal({ "n_plus_ones" => [] }, JSON.parse(response.body))
        end

        def test_n_plus_ones_take_the_period
          clock = StoreExamples::FakeClock.new(StoreExamples::NOW)
          store = MemoryStore.new(clock: clock)
          group = BatchFixture.n_plus_one("last_at" => "2026-12-01T13:30:00Z")
          batch = BatchSchema.validate(BatchFixture.batch("n_plus_ones" => [group]))
          store.ingest(batch, received_at: StoreExamples::NOW)
          request = Rack::MockRequest.new(Api.new(queries: Queries.new(store: store, clock: clock)))

          assert_empty groups_in(request, "15m")
          assert_equal 1, groups_in(request, "1h").size
        end

        def groups_in(request, period)
          JSON.parse(request.get("/services/pedidos/n_plus_ones.json?period=#{period}").body)["n_plus_ones"]
        end

        def test_unknown_resources_and_bad_service_names_are_404
          assert_equal 404, @request.get("/nope.json").status
          assert_equal 404, @request.get("/services/Pedidos/routes.json").status
          assert_equal 404, @request.get("/services/pedidos/unknown.json").status
        end

        def test_an_invalid_period_is_400
          response = @request.get("/solution.json?period=2h")

          assert_equal 400, response.status
          assert_match(/period/, JSON.parse(response.body)["error"])
        end

        def test_other_methods_are_405_with_the_allowed_ones
          response = @request.post("/solution.json")

          assert_equal 405, response.status
          assert_equal "GET, HEAD", response.headers["allow"]
        end

        def test_head_has_the_headers_and_no_body
          response = @request.head("/solution.json")

          assert_equal 200, response.status
          assert_equal "", response.body
          assert_operator response.headers["content-length"].to_i, :>, 0
        end
      end
    end
  end
end

module Boto
  module ManagementUi
    module Monitor
      class ApiJobsTest < Minitest::Test
        def setup
          clock = StoreExamples::FakeClock.new(StoreExamples::NOW)
          store = MemoryStore.new(clock: clock)
          store.ingest(BatchSchema.validate(BatchFixture.batch("jobs" => BatchFixture.jobs)),
                       received_at: StoreExamples::NOW)
          store.ingest(BatchSchema.validate(BatchFixture.batch("service" => "catalogo")),
                       received_at: StoreExamples::NOW)
          @request = Rack::MockRequest.new(Api.new(queries: Queries.new(store: store, clock: clock)))
        end

        def test_jobs_answer_json_for_a_service_with_jobs
          response = @request.get("/services/pedidos/jobs.json?period=1h")

          assert_equal 200, response.status
          assert_equal "application/json", response.headers["content-type"]
          assert_equal 13, JSON.parse(response.body)["totals"]["processed"]
        end

        def test_a_service_without_jobs_is_404
          assert_equal 404, @request.get("/services/catalogo/jobs.json").status
          assert_equal 404, @request.get("/services/ghost/jobs.json").status
        end

        def test_a_bad_period_is_400
          assert_equal 400, @request.get("/services/pedidos/jobs.json?period=2h").status
        end

        def test_a_job_filter_must_be_one_short_text
          long = "a" * (Api::MAX_JOB_LENGTH + 1)

          assert_equal 400, @request.get("/services/pedidos/jobs.json?job=#{long}").status
          assert_equal 400, @request.get("/services/pedidos/jobs.json?job=a&job=b").status
          # Rack does not nest brackets: job[] is just an unknown key, so the filter stays off.
          assert_equal 13, JSON.parse(@request.get("/services/pedidos/jobs.json?job[]=a").body)["totals"]["processed"]
        end

        def test_a_hostile_job_filter_answers_zeros
          response = @request.get("/services/pedidos/jobs.json?job=%3Cscript%3E%27%3B--")

          assert_equal 200, response.status
          assert_equal 0, JSON.parse(response.body)["totals"]["processed"]
        end

        def test_the_job_filter_does_not_reach_other_resources
          assert_equal 200, @request.get("/services/pedidos/routes.json?job=anything").status
        end
      end
    end
  end
end
