# frozen_string_literal: true

require "json"
require "stringio"
require_relative "../test_helper"

class BenchScenariosTest < Minitest::Test
  def test_app_path_points_to_the_ru_file
    expected = File.join(BenchScenarios::ROOT, "apps", "roda", "db.ru")
    assert_equal expected, BenchScenarios.app_path("roda", "db")
    assert_path_exists expected
  end

  def test_hello_always_uses_root
    assert_equal "/", BenchScenarios.path_for("hello", 42)
    assert_equal "/", BenchScenarios.load_path("hello")
  end

  def test_db_paths_cycle_over_seeded_users
    assert_equal "/users/1", BenchScenarios.path_for("db", 0)
    assert_equal "/users/1", BenchScenarios.path_for("db", BenchDatabase::USER_COUNT)
  end

  def test_db_load_path_is_fixed
    assert_equal "/users/500", BenchScenarios.load_path("db")
  end

  def test_hello_and_db_run_on_every_framework
    assert_equal BenchScenarios::FRAMEWORKS, BenchScenarios.frameworks_for("hello")
    assert_equal BenchScenarios::FRAMEWORKS, BenchScenarios.frameworks_for("db")
  end

  def test_db_schema_runs_only_on_boto
    without_redis do
      with_data do
        without_concurrently do
          without_web do
            assert_equal ["boto"], BenchScenarios.frameworks_for("db_schema")
            assert_equal %w[db_schema db_auth db_repository io],
                         BenchScenarios.scenarios_for("boto") - %w[hello hello_telemetry hello_telemetry_plugins db]
            assert_equal %w[hello db], BenchScenarios.scenarios_for("roda")
          end
        end
      end
    end
  end

  def test_io_scenarios_run_only_on_boto
    assert_equal ["boto"], BenchScenarios.frameworks_for("io")
    with_concurrently do
      assert_equal ["boto"], BenchScenarios.frameworks_for("io_concurrently")
    end
    assert_equal %w[hello db], BenchScenarios.scenarios_for("roda")
  end

  def test_io_concurrently_is_left_out_without_concurrency_file
    without_concurrently do
      assert_empty BenchScenarios.frameworks_for("io_concurrently")
      assert_includes BenchScenarios.scenarios_for("boto"), "io"
      refute_includes BenchScenarios.scenarios_for("boto"), "io_concurrently"
    end
  end

  def test_io_scenarios_are_not_counted_for_allocations
    refute BenchScenarios.measures_allocations?("io")
    refute BenchScenarios.measures_allocations?("io_concurrently")
    assert BenchScenarios.measures_allocations?("hello")
    assert BenchScenarios.measures_allocations?("db_auth")
  end

  def test_io_scenarios_use_hello_path
    assert_equal "/", BenchScenarios.load_path("io")
    assert_equal "/", BenchScenarios.load_path("io_concurrently")
    assert_equal "/", BenchScenarios.path_for("io_concurrently", 7)
    assert_path_exists BenchScenarios.app_path("boto", "io")
    assert_path_exists BenchScenarios.app_path("boto", "io_concurrently")
  end

  def test_concurrently_skip_notice_names_the_missing_file
    without_concurrently do
      assert_equal "io_concurrently skipped: gems/boto-rb/lib/boto/concurrency.rb not found",
                   BenchScenarios.concurrently_skip_notice
    end
  end

  def test_concurrently_skip_notice_is_nil_with_the_file
    with_concurrently { assert_nil BenchScenarios.concurrently_skip_notice }
  end

  def test_db_auth_runs_only_on_boto
    assert_equal ["boto"], BenchScenarios.frameworks_for("db_auth")
    assert_equal %w[hello db], BenchScenarios.scenarios_for("roda")
  end

  def test_combinations_skip_unsupported_pairs
    without_redis do
      with_data do
        without_concurrently do
          without_telemetry do
            without_web do
              combinations = BenchScenarios.combinations
              assert_includes combinations, %w[boto db_schema]
              assert_includes combinations, %w[boto db_auth]
              assert_includes combinations, %w[boto db_repository]
              assert_includes combinations, %w[boto io]
              refute_includes combinations, %w[roda db_schema]
              refute_includes combinations, %w[sinatra db_auth]
              refute_includes combinations, %w[roda db_repository]
              refute_includes combinations, %w[roda io]
              assert_equal 10, combinations.size
            end
          end
        end
      end
    end
  end

  def test_combinations_include_db_auth_redis_only_with_redis
    without_redis { refute_includes BenchScenarios.combinations, %w[boto db_auth_redis] }
    with_redis do
      with_data do
        without_concurrently do
          without_telemetry do
            without_web do
              assert_includes BenchScenarios.combinations, %w[boto db_auth_redis]
              assert_equal 11, BenchScenarios.combinations.size
            end
          end
        end
      end
    end
  end

  def test_web_scenarios_run_only_on_boto_with_the_web_gem
    with_web do
      assert_equal ["boto"], BenchScenarios.frameworks_for("web_page")
      assert_equal ["boto"], BenchScenarios.frameworks_for("web_action")
    end
    without_web do
      assert_empty BenchScenarios.frameworks_for("web_page")
      assert_empty BenchScenarios.frameworks_for("web_action")
      assert_empty BenchScenarios.frameworks_for("web_layout")
    end
  end

  def test_web_layout_needs_the_layout_components_too
    with_web do
      with_layout_components { assert_equal ["boto"], BenchScenarios.frameworks_for("web_layout") }
      without_layout_components { assert_empty BenchScenarios.frameworks_for("web_layout") }
    end
  end

  def test_web_layout_skip_notice_names_the_missing_file
    with_web do
      without_layout_components do
        assert_equal "web_layout skipped: #{BenchScenarios::LAYOUT_COMPONENTS_FILE} not found",
                     BenchScenarios.layout_skip_notice
      end
      with_layout_components { assert_nil BenchScenarios.layout_skip_notice }
    end
    without_web { assert_nil BenchScenarios.layout_skip_notice }
  end

  def test_web_layout_requests_the_cart_page_with_html
    request = BenchScenarios.request_for("web_layout")
    assert_predicate request, :get?
    assert_equal "/cart", request.path
    assert_equal "text/html", request.headers.fetch("Accept")
    assert_path_exists BenchScenarios.app_path("boto", "web_layout")
  end

  def test_web_scenarios_request_the_cart_page_and_the_action_endpoint
    assert_equal "/cart", BenchScenarios.load_path("web_page")
    assert_equal "/cart", BenchScenarios.path_for("web_page", 3)
    assert_equal "/_boto/web", BenchScenarios.load_path("web_action")
    assert_equal "/_boto/web", BenchScenarios.path_for("web_action", 3)
    assert_equal "/cart", BenchScenarios.page_path("web_action")
    assert_nil BenchScenarios.page_path("web_page")
    assert_path_exists BenchScenarios.app_path("boto", "web_page")
    assert_path_exists BenchScenarios.app_path("boto", "web_action")
  end

  def test_web_page_request_is_a_get_without_body
    request = BenchScenarios.request_for("web_page")
    assert_predicate request, :get?
    assert_equal "/cart", request.path
    assert_nil request.body
  end

  def test_web_action_request_posts_the_envelope_of_the_page_snapshot
    request = BenchScenarios.request_for("web_action", page: '<boto-view data-snapshot="a&quot;b">')
    assert_equal "POST", request.verb
    assert_equal "/_boto/web", request.path
    assert_equal "a\"b", JSON.parse(request.body).fetch("view")
  end

  def test_web_skip_notice_names_the_missing_folder
    without_web do
      assert_equal "web_page, web_action, web_layout skipped: gems/boto-rb-web not found",
                   BenchScenarios.web_skip_notice
    end
    with_web { assert_nil BenchScenarios.web_skip_notice }
  end

  def test_hello_telemetry_runs_only_on_boto
    with_telemetry do
      assert_equal ["boto"], BenchScenarios.frameworks_for("hello_telemetry")
      assert_includes BenchScenarios.scenarios_for("boto"), "hello_telemetry"
      refute_includes BenchScenarios.scenarios_for("roda"), "hello_telemetry"
    end
  end

  def test_hello_telemetry_is_left_out_without_gem_folder
    without_telemetry do
      assert_empty BenchScenarios.frameworks_for("hello_telemetry")
      refute_includes BenchScenarios.combinations, %w[boto hello_telemetry]
    end
  end

  def test_hello_telemetry_plugins_follows_the_telemetry_gem_folder
    with_telemetry { assert_equal ["boto"], BenchScenarios.frameworks_for("hello_telemetry_plugins") }
    without_telemetry { assert_empty BenchScenarios.frameworks_for("hello_telemetry_plugins") }
    assert_path_exists BenchScenarios.app_path("boto", "hello_telemetry_plugins")
  end

  def test_hello_telemetry_counts_allocations_and_uses_hello_path
    assert BenchScenarios.measures_allocations?("hello_telemetry")
    assert_equal "/", BenchScenarios.load_path("hello_telemetry")
    assert_path_exists BenchScenarios.app_path("boto", "hello_telemetry")
  end

  def test_telemetry_skip_notice_names_the_missing_folder
    without_telemetry do
      assert_equal "hello_telemetry skipped: gems/boto-rb-telemetry not found", BenchScenarios.telemetry_skip_notice
    end
  end

  def test_telemetry_skip_notice_is_nil_with_the_folder
    with_telemetry { assert_nil BenchScenarios.telemetry_skip_notice }
  end

  def test_db_schema_is_a_db_scenario_with_the_same_paths
    assert BenchScenarios.db_scenario?("db_schema")
    assert_equal "/users/500", BenchScenarios.load_path("db_schema")
    assert_equal "/users/1", BenchScenarios.path_for("db_schema", 0)
    assert_path_exists BenchScenarios.app_path("boto", "db_schema")
  end

  def test_db_auth_is_a_db_scenario_with_the_same_paths
    assert BenchScenarios.db_scenario?("db_auth")
    assert_equal "/users/500", BenchScenarios.load_path("db_auth")
    assert_equal "/users/1", BenchScenarios.path_for("db_auth", 0)
    assert_path_exists BenchScenarios.app_path("boto", "db_auth")
  end

  def test_db_auth_redis_is_a_db_scenario_with_its_own_app
    assert BenchScenarios.db_scenario?("db_auth_redis")
    assert_equal "/users/500", BenchScenarios.load_path("db_auth_redis")
    assert_equal "/users/1", BenchScenarios.path_for("db_auth_redis", 0)
    assert_path_exists BenchScenarios.app_path("boto", "db_auth_redis")
  end

  def test_db_repository_is_a_db_scenario_with_its_own_app
    assert BenchScenarios.db_scenario?("db_repository")
    assert_equal "/users/500", BenchScenarios.load_path("db_repository")
    assert_equal "/users/1", BenchScenarios.path_for("db_repository", 0)
    assert_path_exists BenchScenarios.app_path("boto", "db_repository")
  end

  def test_db_auth_redis_runs_only_on_boto_when_redis_is_available
    with_redis do
      with_data do
        without_concurrently do
          without_telemetry do
            without_web do
              assert_equal ["boto"], BenchScenarios.frameworks_for("db_auth_redis")
              assert_equal %w[hello db db_schema db_auth db_auth_redis db_repository io],
                           BenchScenarios.scenarios_for("boto")
            end
          end
        end
      end
    end
  end

  def test_db_auth_redis_is_left_out_without_redis
    without_redis do
      assert_empty BenchScenarios.frameworks_for("db_auth_redis")
      refute_includes BenchScenarios.scenarios_for("boto"), "db_auth_redis"
    end
  end

  def test_db_repository_runs_only_on_boto_when_data_gem_is_present
    with_data do
      assert_equal ["boto"], BenchScenarios.frameworks_for("db_repository")
      assert_includes BenchScenarios.scenarios_for("boto"), "db_repository"
    end
  end

  def test_db_repository_is_left_out_without_data_gem
    without_data do
      assert_empty BenchScenarios.frameworks_for("db_repository")
      refute_includes BenchScenarios.scenarios_for("boto"), "db_repository"
      refute_includes BenchScenarios.combinations, %w[boto db_repository]
    end
  end

  def test_db_repository_postgres_runs_only_on_boto_with_data_gem_and_postgres_url
    with_data { with_postgres { assert_equal ["boto"], BenchScenarios.frameworks_for("db_repository_postgres") } }
    with_data { without_postgres { assert_empty BenchScenarios.frameworks_for("db_repository_postgres") } }
    without_data { with_postgres { assert_empty BenchScenarios.frameworks_for("db_repository_postgres") } }
  end

  def test_postgres_available_reads_the_test_url
    assert BenchScenarios.postgres_available?(env: { "BOTO_TEST_POSTGRES_URL" => "postgres://localhost/boto_test" })
    refute BenchScenarios.postgres_available?(env: {})
    refute BenchScenarios.postgres_available?(env: { "BOTO_TEST_POSTGRES_URL" => "" })
  end

  def test_warn_skipped_names_db_repository_postgres_without_url
    out = StringIO.new
    with_redis { with_data { with_concurrently { without_postgres { BenchScenarios.warn_skipped(io: out) } } } }
    assert_includes out.string, "db_repository_postgres skipped: BOTO_TEST_POSTGRES_URL not set\n"
  end

  def test_only_db_auth_scenarios_send_authorization_header
    assert_equal({ "Authorization" => "Bearer bench-token" }, BenchScenarios.headers_for("db_auth"))
    assert_equal({ "HTTP_AUTHORIZATION" => "Bearer bench-token" }, BenchScenarios.rack_env_for("db_auth"))
    assert_equal({ "HTTP_AUTHORIZATION" => "Bearer bench-token" }, BenchScenarios.rack_env_for("db_auth_redis"))
    assert_empty BenchScenarios.headers_for("db")
    assert_empty BenchScenarios.headers_for("hello")
    assert_empty BenchScenarios.rack_env_for("db_schema")
    assert_empty BenchScenarios.rack_env_for("db_repository")
  end

  def test_matrix_holds_only_supported_combinations
    without_redis do
      with_data do
        without_concurrently do
          without_telemetry do
            without_web do
              matrix = BenchScenarios.matrix { |framework, scenario| "#{framework}/#{scenario}" }
              assert_equal({ "hello" => "boto/hello", "db" => "boto/db", "db_schema" => "boto/db_schema",
                             "db_auth" => "boto/db_auth", "db_repository" => "boto/db_repository", "io" => "boto/io" },
                           matrix["boto"])
              assert_equal({ "hello" => "roda/hello", "db" => "roda/db" }, matrix["roda"])
              assert_equal BenchScenarios::FRAMEWORKS, matrix.keys
            end
          end
        end
      end
    end
  end

  def test_matrix_only_drops_rejected_scenarios
    without_redis do
      with_data do
        without_concurrently do
          matrix = BenchScenarios.matrix(only: BenchScenarios.method(:measures_allocations?)) do |_f, scenario|
            scenario
          end
          refute_includes matrix["boto"].keys, "io"
          assert_equal %w[hello db], matrix["roda"].keys
        end
      end
    end
  end

  def test_matrix_includes_db_auth_redis_with_redis
    with_redis do
      matrix = BenchScenarios.matrix { |framework, scenario| "#{framework}/#{scenario}" }
      assert_equal "boto/db_auth_redis", matrix["boto"]["db_auth_redis"]
      refute_includes matrix["roda"].keys, "db_auth_redis"
    end
  end

  def test_redis_url_uses_env_or_default
    assert_equal BenchScenarios::REDIS_DEFAULT_URL, BenchScenarios.redis_url(env: {})
    assert_equal "redis://10.0.0.5:6390/1", BenchScenarios.redis_url(env: { "REDIS_URL" => "redis://10.0.0.5:6390/1" })
  end

  def test_boto_root_uses_env_or_the_repo_root
    assert_equal "/checkout/boto", BenchScenarios.boto_root(env: { "BOTO_ROOT" => "/checkout/boto" })
    assert_equal File.expand_path("..", BenchScenarios::ROOT), BenchScenarios.boto_root(env: {})
  end

  def test_redis_endpoint_shows_only_host_and_port
    assert_equal "10.0.0.5:6390", BenchScenarios.redis_endpoint("redis://:secret@10.0.0.5:6390/0")
    assert_equal "127.0.0.1:6379", BenchScenarios.redis_endpoint("redis://127.0.0.1/0")
    assert_equal "invalid REDIS_URL", BenchScenarios.redis_endpoint("redis://bad host/0")
  end

  def test_redis_reachable_is_false_when_nothing_listens
    refute BenchScenarios.redis_reachable?("redis://127.0.0.1:1/0")
  end

  def test_redis_skip_notice_is_nil_with_redis
    with_redis { assert_nil BenchScenarios.redis_skip_notice }
  end

  def test_warn_skipped_prints_one_line_without_redis
    out = StringIO.new
    without_redis { with_data { with_concurrently { with_postgres { BenchScenarios.warn_skipped(io: out) } } } }
    assert_match(/\Adb_auth_redis skipped: Redis not available at \S+:\d+\n\z/, out.string)
  end

  def test_warn_skipped_names_db_repository_without_data_gem
    out = StringIO.new
    with_redis { without_data { with_concurrently { with_postgres { BenchScenarios.warn_skipped(io: out) } } } }
    assert_equal "db_repository skipped: gems/boto-rb-data not found\n", out.string
  end

  def test_warn_skipped_is_silent_with_redis_and_data
    out = StringIO.new
    with_redis { with_data { with_concurrently { with_postgres { BenchScenarios.warn_skipped(io: out) } } } }
    assert_empty out.string
  end

  def test_warn_skipped_names_io_concurrently_without_concurrency_file
    out = StringIO.new
    with_redis { with_data { without_concurrently { with_postgres { BenchScenarios.warn_skipped(io: out) } } } }
    assert_equal "io_concurrently skipped: gems/boto-rb/lib/boto/concurrency.rb not found\n", out.string
  end

  def test_only_limits_the_scenarios
    assert BenchScenarios.scenario_enabled?("hello", only: "")
    assert BenchScenarios.scenario_enabled?("hello", only: "db,hello")
    refute BenchScenarios.scenario_enabled?("hello", only: "db")
  end
end
