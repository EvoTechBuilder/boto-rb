# frozen_string_literal: true

require "uri"
require_relative "database"
require_relative "request"
require_relative "web_action"

# Which frameworks run each scenario. db_schema, db_auth, db_auth_redis and db_repository only exist for boto: the
# returns DSL, the boto security plugins and the Repository have no equivalent in roda or sinatra, so they measure
# boto alone. db_auth_redis also needs a Redis, db_repository needs the boto-rb-data gem folder, io_concurrently
# needs the concurrency file of the boto gem and hello_telemetry needs the boto-rb-telemetry gem folder: when one of
# them is missing, the scenario is left out of every combination. db_repository_postgres is db_repository on a real
# PostgreSQL, run only when BOTO_TEST_POSTGRES_URL is set (as the gem tests do).
# io and io_concurrently wait on sleep, so they measure waiting, not allocations (see measures_allocations?).
module BenchScenarios
  ROOT = File.expand_path("..", __dir__)
  FRAMEWORKS = %w[boto roda sinatra].freeze
  BOTO_ONLY = %w[boto].freeze
  REDIS_SCENARIO = "db_auth_redis"
  DATA_SCENARIO = "db_repository"
  DATA_GEM_DIR = "gems/boto-rb-data"
  POSTGRES_SCENARIO = "db_repository_postgres"
  POSTGRES_URL_VARIABLE = "BOTO_TEST_POSTGRES_URL"
  CONCURRENTLY_SCENARIO = "io_concurrently"
  CONCURRENTLY_FILE = "gems/boto-rb/lib/boto/concurrency.rb"
  IO_SCENARIOS = %w[io io_concurrently].freeze
  TELEMETRY_SCENARIO = "hello_telemetry"
  TELEMETRY_PLUGINS_SCENARIO = "hello_telemetry_plugins"
  TELEMETRY_GEM_DIR = "gems/boto-rb-telemetry"
  WEB_PAGE_SCENARIO = "web_page"
  WEB_ACTION_SCENARIO = "web_action"
  WEB_LAYOUT_SCENARIO = "web_layout"
  WEB_SCENARIOS = [WEB_PAGE_SCENARIO, WEB_ACTION_SCENARIO, WEB_LAYOUT_SCENARIO].freeze
  WEB_GEM_DIR = "gems/boto-rb-web"
  # The component tags of a layout (proposta 0067): web_layout needs them, so a base without the file skips it.
  LAYOUT_COMPONENTS_FILE = "gems/boto-rb-web/lib/boto/web/layouts/component_tags.rb"
  WEB_PAGE_PATH = "/cart"
  WEB_ACTIONS_PATH = "/_boto/web"
  FRAMEWORKS_BY_SCENARIO = {
    "hello" => FRAMEWORKS,
    TELEMETRY_SCENARIO => BOTO_ONLY,
    TELEMETRY_PLUGINS_SCENARIO => BOTO_ONLY,
    "db" => FRAMEWORKS,
    "db_schema" => BOTO_ONLY,
    "db_auth" => BOTO_ONLY,
    REDIS_SCENARIO => BOTO_ONLY,
    DATA_SCENARIO => BOTO_ONLY,
    POSTGRES_SCENARIO => BOTO_ONLY,
    "io" => BOTO_ONLY,
    CONCURRENTLY_SCENARIO => BOTO_ONLY,
    WEB_PAGE_SCENARIO => BOTO_ONLY,
    WEB_ACTION_SCENARIO => BOTO_ONLY,
    WEB_LAYOUT_SCENARIO => BOTO_ONLY
  }.freeze
  LOAD_PATHS = { WEB_PAGE_SCENARIO => WEB_PAGE_PATH, WEB_ACTION_SCENARIO => WEB_ACTIONS_PATH,
                 WEB_LAYOUT_SCENARIO => WEB_PAGE_PATH }.freeze
  NAMES = FRAMEWORKS_BY_SCENARIO.keys.freeze
  DB_SCENARIOS = %w[db db_schema db_auth db_auth_redis db_repository db_repository_postgres].freeze
  HELLO_PATH = "/"
  DB_LOAD_PATH = "/users/500"
  DB_PATH_PREFIX = "/users/"
  AUTH_TOKEN = "bench-token"
  AUTH_HEADERS = { "Authorization" => "Bearer #{AUTH_TOKEN}" }.freeze
  # Requests of these scenarios must carry the headers. The token matches apps/boto/db_auth*.ru.
  # The cart page answers HTML to a browser and JSON to any other client, so its GET asks for HTML (as a browser does).
  WEB_PAGE_HEADERS = { "Accept" => "text/html" }.freeze
  HEADERS_BY_SCENARIO = {
    "db_auth" => AUTH_HEADERS,
    REDIS_SCENARIO => AUTH_HEADERS,
    WEB_PAGE_SCENARIO => WEB_PAGE_HEADERS,
    WEB_LAYOUT_SCENARIO => WEB_PAGE_HEADERS
  }.freeze
  NO_HEADERS = {}.freeze
  REDIS_DEFAULT_URL = "redis://127.0.0.1:6379/15"
  REDIS_DEFAULT_PORT = 6379
  REDIS_PROBE_TIMEOUT = 0.2
  REDIS_PING_REPLY = "PONG"

  def self.app_path(framework, scenario)
    File.join(ROOT, "apps", framework, "#{scenario}.ru")
  end

  def self.headers_for(scenario) = HEADERS_BY_SCENARIO.fetch(scenario, NO_HEADERS)

  # Rack env keys for the same headers: "Authorization" becomes "HTTP_AUTHORIZATION".
  def self.rack_env_for(scenario)
    headers_for(scenario).to_h { |name, value| ["HTTP_#{name.upcase.tr('-', '_')}", value] }
  end

  def self.frameworks_for(scenario)
    return [] unless scenario_enabled?(scenario)

    FRAMEWORKS_BY_SCENARIO.fetch(scenario)
  end

  # BENCH_ONLY=web_action,web_layout measures only those scenarios.
  def self.scenario_enabled?(scenario, only: ENV.fetch("BENCH_ONLY", ""))
    return false unless only.empty? || only.split(",").include?(scenario)

    case scenario
    when REDIS_SCENARIO then redis_available?
    when DATA_SCENARIO then data_available?
    when POSTGRES_SCENARIO then data_available? && postgres_available?
    when CONCURRENTLY_SCENARIO then concurrently_available?
    when TELEMETRY_SCENARIO, TELEMETRY_PLUGINS_SCENARIO then telemetry_available?
    when WEB_LAYOUT_SCENARIO then web_available? && layout_components_available?
    when *WEB_SCENARIOS then web_available?
    else true
    end
  end

  def self.scenarios_for(framework) = NAMES.select { |scenario| frameworks_for(scenario).include?(framework) }

  def self.combinations
    FRAMEWORKS.flat_map { |framework| scenarios_for(framework).map { |scenario| [framework, scenario] } }
  end

  # { framework => { scenario => yield(framework, scenario) } }, only over supported combinations.
  # `only` drops the scenarios it rejects, e.g. the IO ones when counting allocations.
  def self.matrix(only: ->(_scenario) { true })
    FRAMEWORKS.to_h do |framework|
      scenarios = scenarios_for(framework).select(&only)
      [framework, scenarios.to_h { |scenario| [scenario, yield(framework, scenario)] }]
    end
  end

  def self.measures_allocations?(scenario) = !IO_SCENARIOS.include?(scenario)

  # Probed once per process: the answer does not change during a run.
  def self.redis_available?
    return @redis_available if defined?(@redis_available)

    @redis_available = redis_reachable?(redis_url)
  end

  def self.redis_url(env: ENV) = env.fetch("REDIS_URL", REDIS_DEFAULT_URL)

  # Any failure means unavailable, including redis-client missing from the bundle (a LoadError, not a StandardError).
  def self.redis_reachable?(url)
    require "redis-client"
    client = RedisClient.new(url: url, connect_timeout: REDIS_PROBE_TIMEOUT)
    client.call("PING") == REDIS_PING_REPLY
  rescue StandardError, LoadError
    false
  ensure
    client&.close
  end

  # Only host:port goes into messages: the URL may carry a password.
  def self.redis_endpoint(url)
    uri = URI.parse(url)
    "#{uri.host}:#{uri.port || REDIS_DEFAULT_PORT}"
  rescue URI::InvalidURIError
    "invalid REDIS_URL"
  end

  # The same root the Gemfile reads, so the scenario is skipped exactly when the gem is not bundled.
  def self.boto_root(env: ENV) = env.fetch("BOTO_ROOT", File.expand_path("..", ROOT))

  def self.data_available? = File.directory?(File.join(boto_root, DATA_GEM_DIR))

  def self.postgres_available?(env: ENV) = !env.fetch(POSTGRES_URL_VARIABLE, "").empty?

  def self.concurrently_available? = File.file?(File.join(boto_root, CONCURRENTLY_FILE))

  def self.telemetry_available? = File.directory?(File.join(boto_root, TELEMETRY_GEM_DIR))

  def self.web_available? = File.directory?(File.join(boto_root, WEB_GEM_DIR))

  def self.layout_components_available? = File.file?(File.join(boto_root, LAYOUT_COMPONENTS_FILE))

  def self.redis_skip_notice
    return if redis_available?

    "#{REDIS_SCENARIO} skipped: Redis not available at #{redis_endpoint(redis_url)}"
  end

  def self.data_skip_notice
    return if data_available?

    "#{DATA_SCENARIO} skipped: #{DATA_GEM_DIR} not found"
  end

  def self.postgres_skip_notice
    return if postgres_available?

    "#{POSTGRES_SCENARIO} skipped: #{POSTGRES_URL_VARIABLE} not set"
  end

  def self.concurrently_skip_notice
    return if concurrently_available?

    "#{CONCURRENTLY_SCENARIO} skipped: #{CONCURRENTLY_FILE} not found"
  end

  def self.telemetry_skip_notice
    return if telemetry_available?

    "#{TELEMETRY_SCENARIO} skipped: #{TELEMETRY_GEM_DIR} not found"
  end

  def self.web_skip_notice
    return if web_available?

    "#{WEB_SCENARIOS.join(', ')} skipped: #{WEB_GEM_DIR} not found"
  end

  def self.layout_skip_notice
    return if !web_available? || layout_components_available?

    "#{WEB_LAYOUT_SCENARIO} skipped: #{LAYOUT_COMPONENTS_FILE} not found"
  end

  def self.skip_notices
    [redis_skip_notice, data_skip_notice, postgres_skip_notice, concurrently_skip_notice, telemetry_skip_notice, web_skip_notice,
     layout_skip_notice].compact
  end

  def self.warn_skipped(io: $stderr)
    skip_notices.each { io.puts(it) }
  end

  def self.db_scenario?(scenario) = DB_SCENARIOS.include?(scenario)

  def self.load_path(scenario)
    LOAD_PATHS.fetch(scenario) { db_scenario?(scenario) ? DB_LOAD_PATH : HELLO_PATH }
  end

  # Spreads db requests over every seeded user so the lookup is not always the same row.
  def self.path_for(scenario, index)
    return load_path(scenario) unless db_scenario?(scenario)

    "#{DB_PATH_PREFIX}#{(index % BenchDatabase::USER_COUNT) + 1}"
  end

  # The page a scenario needs before its request (the cart action takes the snapshot from it), or nil.
  def self.page_path(scenario) = scenario == WEB_ACTION_SCENARIO ? WEB_PAGE_PATH : nil

  # The GET of that page, with the headers of the web page scenario, or nil when the scenario needs no page.
  def self.page_request(scenario)
    path = page_path(scenario)
    path && BenchRequest.new(path:, headers: headers_for(WEB_PAGE_SCENARIO))
  end

  # The request the load tools repeat. `page` is the body of page_path(scenario), when the scenario has one.
  def self.request_for(scenario, path: load_path(scenario), page: nil)
    return BenchWebAction.request(page, path:) if scenario == WEB_ACTION_SCENARIO

    BenchRequest.new(path:, headers: headers_for(scenario))
  end
end
