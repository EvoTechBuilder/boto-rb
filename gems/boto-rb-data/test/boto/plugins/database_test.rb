# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

# Only this namespace has a repository, so the other plugin tests never run the schema check.
module SchemaCheckShop
  Thing = Data.define(:id, :price)

  class ThingRepository < Boto::Repository
    entity Thing
    table :things
  end
end

class DatabasePluginTest < Minitest::Test
  MEMORY_URL = "sqlite::memory:"
  MEMORY_YAML = "test:\n  url: \"sqlite::memory:\"\n"
  SECRET_URL = "postgres://app:s3cret@127.0.0.1:1/shop"
  MISSING_DIR_URL = "sqlite:///nao/existe/x.db"

  def setup
    @plugins = []
    @dirs = []
  end

  def teardown
    @plugins.each(&:stop)
    Boto::Database::Connections.unregister(DatabaseTestShop)
    @dirs.each { FileUtils.remove_entry(_1) }
  end

  def test_without_url_it_reads_config_database_yml_of_the_project
    plugin = build_plugin(project_dir: project_with_yaml("test:\n  url: \"sqlite::memory:\"\n  pool: 2\n"))

    assert_includes plugin.inspect, "pool=2"
    assert_includes plugin.inspect, MEMORY_URL
  end

  def test_file_connection_registers_and_answers_the_health_check
    dir = project_with_yaml(<<~YAML)
      test:
        adapter: sqlite
        database: ":memory:"
    YAML
    plugin = build_plugin(project_dir: dir)
    plugin.attach(app_named(DatabaseTestShop))
    @plugins << plugin
    plugin.start

    assert Boto::Database::Connections.registered?(DatabaseTestShop)
    assert plugin.health_checks.fetch(:database).call
  end

  def test_without_project_file_it_fails_at_boot
    error = assert_raises(ArgumentError) { build_plugin(project_dir: nil) }

    assert_equal "database: needs config/database.yml in the project", error.message
  end

  def test_project_without_database_yml_fails_at_boot
    error = assert_raises(ArgumentError) { build_plugin(project_dir: Dir.mktmpdir.tap { @dirs << _1 }) }

    assert_equal "database: needs config/database.yml in the project", error.message
  end

  def test_url_option_was_removed_and_names_the_file
    error = assert_raises(ArgumentError) { build_plugin(url: MEMORY_URL) }

    assert_equal "database: url: was removed in 1.0; move it to config/database.yml", error.message
  end

  def test_pool_option_overrides_the_file_pool
    dir = project_with_yaml("test:\n  url: \"sqlite::memory:\"\n  pool: 2\n")

    assert_includes build_plugin(project_dir: dir, pool: 4).inspect, "pool=4"
  end

  def test_pool_must_be_a_positive_integer
    [0, "x", 2.0].each do |pool|
      error = assert_raises(ArgumentError) { build_plugin(pool: pool) }

      assert_equal "database: pool must be a positive Integer", error.message
    end
  end

  def test_start_registers_and_stop_unregisters
    plugin = start_plugin

    assert Boto::Database::Connections.registered?(DatabaseTestShop)

    plugin.stop

    refute Boto::Database::Connections.registered?(DatabaseTestShop)
  end

  def test_start_watches_the_pool_with_the_query_hook
    start_plugin
    statements = []
    handle = Boto::Database::QueryHook.subscribe(->(sql, _seconds) { statements << sql })

    Boto::Database::Connections.for(DatabaseTestShop).select("SELECT 1")

    assert_equal ["SELECT 1"], statements
  ensure
    Boto::Database::QueryHook.unsubscribe(handle)
  end

  def test_logger_option_was_removed_and_names_the_replacement
    error = assert_raises(ArgumentError) { build_plugin(logger: Object.new) }

    assert_equal "the :database logger option was removed in Boto 3.0; use :telemetry or pool.instrument",
                 error.message
  end

  def test_stop_twice_does_not_fail
    plugin = start_plugin

    plugin.stop
    plugin.stop

    refute Boto::Database::Connections.registered?(DatabaseTestShop)
  end

  def test_database_health_check_is_ok_with_a_working_connection
    plugin = start_plugin

    assert plugin.health_checks.fetch(:database).call
  end

  def test_connection_failure_hides_the_url
    plugin = build_plugin(project_dir: project_with_url(MISSING_DIR_URL))
    plugin.attach(app_named(DatabaseTestShop))

    error = assert_raises(Boto::Database::ConnectionError) { plugin.start }

    assert_equal "database: could not connect (Boto::Orm::ConnectionError)", error.message
    refute_includes error.message, "nao/existe"
    assert_nil error.cause
    refute Boto::Database::Connections.registered?(DatabaseTestShop)
  end

  def test_connection_failure_does_not_leak_the_password
    plugin = build_plugin(project_dir: project_with_url(SECRET_URL))
    plugin.attach(app_named(DatabaseTestShop))

    error = assert_raises(Boto::Database::ConnectionError) { plugin.start }

    refute_includes error.message, "s3cret"
    refute_includes error.message, "127.0.0.1"
    assert_nil error.cause
  end

  def test_inspect_masks_the_password_of_the_url
    plugin = build_plugin(project_dir: project_with_url(SECRET_URL))

    assert_includes plugin.inspect, "postgres://app:***@127.0.0.1:1/shop"
    refute_includes plugin.inspect, "s3cret"
  end

  def test_inspect_does_not_show_the_password_field
    dir = project_with_yaml(<<~YAML)
      test:
        adapter: postgres
        host: 127.0.0.1
        database: shop
        username: app
        password: s3cret
    YAML

    plugin = build_plugin(project_dir: dir)

    assert_includes plugin.inspect, "database"
    refute_includes plugin.inspect, "s3cret"
  end

  def test_start_fails_when_a_repository_has_no_table_and_registers_nothing
    plugin = build_plugin
    plugin.attach(app_named(SchemaCheckShop))

    error = assert_raises(Boto::Repository::SchemaMismatch) { plugin.start }

    assert_equal "SchemaCheckShop::ThingRepository: table things does not exist", error.message
    refute Boto::Database::Connections.registered?(SchemaCheckShop)
  end

  def test_an_in_memory_database_keeps_one_connection_whatever_the_pool
    start_plugin(pool: 4)

    assert_equal 1, Boto::Database::Connections.for(DatabaseTestShop).stats[:size]
  end

  def test_open_connection_returns_a_new_unregistered_pool
    plugin = build_plugin
    pool = plugin.open_connection
    other = plugin.open_connection

    assert_instance_of Boto::Orm::Pool, pool
    refute_same pool, other
    refute Boto::Database::Connections.registered?(DatabaseTestShop)
    assert pool.select("SELECT 1")
  ensure
    [pool, other].compact.each(&:disconnect)
  end

  def test_open_connection_hides_the_url_on_failure
    error = assert_raises(Boto::Database::ConnectionError) do
      build_plugin(project_dir: project_with_url(MISSING_DIR_URL)).open_connection
    end

    assert_equal "database: could not connect (Boto::Orm::ConnectionError)", error.message
  end

  def test_relative_sqlite_file_is_created_in_the_project_folder
    dir = project_with_yaml("test:\n  url: \"sqlite://db/test.sqlite3\"\n")
    database = build_plugin(project_dir: dir).open_connection

    assert File.file?(File.join(dir, "db", "test.sqlite3"))
  ensure
    database&.disconnect
  end

  def test_the_file_reads_the_project_credentials
    dir = project_with_yaml("test:\n  adapter: sqlite\n  database: \"<%= credentials.fetch(:db, :path) %>\"\n")
    credentials = Boto::Credentials.new({ db: { path: ":memory:" } }, project: "shop")
    plugin = build_plugin(project_dir: dir, project_credentials: credentials)

    assert_includes plugin.inspect, ":memory:"
    database = plugin.open_connection
    assert database.select("SELECT 1")
  ensure
    database&.disconnect
  end

  def test_a_missing_credential_fails_at_boot_with_its_path
    dir = project_with_yaml("test:\n  adapter: sqlite\n  database: \"<%= credentials.fetch(:db, :path) %>\"\n")
    credentials = Boto::Credentials.empty(project: "shop")
    error = assert_raises(Boto::Database::ConfigFile::Error) { build_plugin(project_dir: dir, project_credentials: credentials) }

    assert_equal "#{File.join(dir, "config", "database.yml")}: credentials key not found: db.path", error.message
  end

  private

  def build_plugin(project_dir: project_with_yaml(MEMORY_YAML), **options)
    Boto::Plugins::Database.new(env_name: "test", env: {}, project_dir: project_dir, **options)
  end

  def project_with_url(url) = project_with_yaml("test:\n  url: #{url.inspect}\n")

  def project_with_yaml(text)
    dir = Dir.mktmpdir("database-plugin")
    @dirs << dir
    FileUtils.mkdir_p(File.join(dir, "config"))
    File.write(File.join(dir, "config", "database.yml"), text)
    dir
  end

  def start_plugin(**options)
    plugin = build_plugin(**options)
    plugin.attach(app_named(DatabaseTestShop))
    @plugins << plugin
    plugin.start
    plugin
  end

  def app_named(namespace)
    Struct.new(:title).new(namespace.name)
  end
end
