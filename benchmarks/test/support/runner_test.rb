# frozen_string_literal: true

require "stringio"
require_relative "../test_helper"
require_relative "../../support/runner"

class BenchRunnerTest < Minitest::Test
  FAKE_RESULT = { rps: 1000.0, p99_ms: 12.5 }.freeze
  FAKE_ALLOCATIONS = {
    "boto" => { "hello" => 1.0, "db" => 2.0, "db_schema" => 3.0, "db_auth" => 8.0, "db_auth_redis" => 9.0,
                "db_repository" => 10.0 },
    "roda" => { "hello" => 4.0, "db" => 5.0 },
    "sinatra" => { "hello" => 6.0, "db" => 7.0 }
  }.freeze
  # boto: hello, db, db_schema, db_auth, db_repository, io; roda: hello, db; sinatra: hello, db
  # (db_auth_redis only with Redis, db_repository only with the boto-rb-data folder,
  # io_concurrently only with the concurrency file, hello_telemetry only with the boto-rb-telemetry folder: all left out
  # here, see run_without_redis)
  COMBINATIONS = 10
  ROUNDS = BenchRunner::ROUNDS
  TOTAL = COMBINATIONS * ROUNDS
  HEADER = "Benchmark: boto, roda, sinatra (fake-tool), #{TOTAL} medições " \
           "(#{COMBINATIONS} combinações x #{ROUNDS} rodadas)\n"
  AUTH = { "Authorization" => "Bearer bench-token" }.freeze

  class FakeLoadTest
    attr_reader :name, :headers_seen

    def initialize(failure: nil)
      @name = "fake-tool"
      @failure = failure
      @headers_seen = []
    end

    def warm_up(_url, request) = @headers_seen << request.headers

    def measure(_url, _request)
      raise @failure if @failure

      FAKE_RESULT
    end
  end

  # The page of the cart: the action's request is built from its data-snapshot.
  FAKE_PAGE = '<boto-view data-snapshot="snapshot-token&quot;">'
  FakeServer = Struct.new(:url) do
    def ensure_ok!(_request) = FAKE_PAGE
  end

  FAKE_SERVER_FACTORY = ->(_app_path, &block) { block.call(FakeServer.new("http://fake")) }

  def build_runner(out:, quick: false, load_test: FakeLoadTest.new)
    BenchRunner.new(load_test: load_test, allocations: FAKE_ALLOCATIONS, quick: quick,
                    out: out, server_factory: FAKE_SERVER_FACTORY)
  end

  # Runs with db_auth_redis, io_concurrently, hello_telemetry and the web scenarios left out and db_repository in, so
  # the combination count is COMBINATIONS.
  def run_without_redis(**)
    without_redis do
      with_data do
        without_concurrently do
          without_telemetry do
            without_web do
              build_runner(**).run
            end
          end
        end
      end
    end
  end

  def test_prints_header_and_one_progress_line_per_round
    out = StringIO.new
    run_without_redis(out: out)

    lines = out.string.lines
    assert_equal HEADER, lines.first
    assert_equal TOTAL, lines.size - 1
    assert_equal "[1/#{TOTAL}] boto hello round 1/#{ROUNDS} ... 1000 req/s, p99 12.5 ms\n", lines[1]
    assert_equal (1..TOTAL).to_a, lines.drop(1).map { |line| line[%r{\A\[(\d+)/}, 1].to_i }
    lines.drop(1).each { |line| assert line.end_with?(" 1000 req/s, p99 12.5 ms\n"), line }
  end

  def test_quick_runs_one_round_per_combination
    out = StringIO.new
    run_without_redis(out: out, quick: true)

    lines = out.string.lines
    assert_equal "Benchmark: boto, roda, sinatra (fake-tool), #{COMBINATIONS} medições " \
                 "(#{COMBINATIONS} combinações x 1 rodadas)\n", lines.first
    assert_equal COMBINATIONS, lines.size - 1
    assert_equal "[#{COMBINATIONS}/#{COMBINATIONS}] sinatra db round 1/1 ... 1000 req/s, p99 12.5 ms\n", lines.last
  end

  def test_failed_round_ends_line_with_message_and_reraises
    out = StringIO.new
    load_test = FakeLoadTest.new(failure: RuntimeError.new("boom"))

    assert_raises(RuntimeError) { run_without_redis(out: out, load_test: load_test) }
    assert_equal HEADER, out.string.lines.first
    assert_equal "[1/#{TOTAL}] boto hello round 1/#{ROUNDS} ... falhou: boom\n", out.string.lines.last
  end

  def test_run_returns_summarized_results_by_framework
    result = run_without_redis(out: StringIO.new)

    assert_equal({ "rps" => 1000.0, "p99_ms" => 12.5, "allocations" => 1.0 }, result["boto"]["hello"])
    assert_equal %w[hello db db_schema db_auth db_repository io], result["boto"].keys
    assert_equal %w[hello db], result["sinatra"].keys
  end

  def test_io_scenarios_have_no_allocations
    result = run_without_redis(out: StringIO.new)

    assert_nil result["boto"]["io"]["allocations"]
    assert_in_delta(1000.0, result["boto"]["io"]["rps"])
  end

  def test_io_concurrently_runs_only_with_concurrency_file
    result = without_redis do
      with_data { with_concurrently { without_telemetry { without_web { build_runner(out: StringIO.new).run } } } }
    end

    assert_equal %w[hello db db_schema db_auth db_repository io io_concurrently], result["boto"].keys
    assert_nil result["boto"]["io_concurrently"]["allocations"]
  end

  def test_db_repository_is_left_out_without_data_gem
    result = without_redis do
      without_data do
        without_concurrently do
          without_telemetry do
            without_web do
              build_runner(out: StringIO.new).run
            end
          end
        end
      end
    end

    assert_equal %w[hello db db_schema db_auth io], result["boto"].keys
  end

  def test_web_scenarios_run_only_with_the_web_gem_and_only_for_boto
    result = without_redis do
      with_data do
        without_concurrently do
          without_telemetry do
            with_web { with_layout_components { build_runner(out: StringIO.new).run } }
          end
        end
      end
    end

    assert_equal %w[hello db db_schema db_auth db_repository io web_page web_action web_layout], result["boto"].keys
    assert_equal %w[hello db], result["sinatra"].keys
  end

  def test_only_db_auth_rounds_send_authorization_header
    load_test = FakeLoadTest.new
    run_without_redis(out: StringIO.new, load_test: load_test)

    assert_includes load_test.headers_seen, AUTH
    assert_includes load_test.headers_seen, {}
    assert_equal ROUNDS, load_test.headers_seen.count(AUTH)
  end

  def test_db_auth_redis_runs_with_auth_when_redis_is_available
    load_test = FakeLoadTest.new
    result = with_redis do
      with_data do
        without_concurrently do
          without_telemetry do
            without_web do
              build_runner(out: StringIO.new, load_test: load_test).run
            end
          end
        end
      end
    end

    assert_equal %w[hello db db_schema db_auth db_auth_redis db_repository io], result["boto"].keys
    assert_equal 2 * ROUNDS, load_test.headers_seen.count(AUTH)
  end
end
