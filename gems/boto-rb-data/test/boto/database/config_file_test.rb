# frozen_string_literal: true

require "test_helper"
require "tmpdir"

class ConfigFileTest < Minitest::Test
  PATH = "/app/config/database.yml"
  SECRET = "s3cret"

  def parse(text, env_name: "production", env: {}, project_dir: nil, credentials: nil)
    Boto::Database::ConfigFile.parse(text, path: PATH, env_name: env_name, env: env, project_dir: project_dir,
                                           credentials: credentials)
  end

  def assert_config_error(message, text, **)
    error = assert_raises(Boto::Database::ConfigFile::Error) { parse(text, **) }

    assert_equal message, error.message
  end

  def test_url_with_the_default_pool
    settings = parse("production:\n  url: \"sqlite::memory:\"\n")

    assert_equal "sqlite::memory:", settings.url
    assert_equal({}, settings.options)
    assert_equal 5, settings.pool
  end

  def test_relative_sqlite_url_is_anchored_to_the_project_dir
    settings = parse("production:\n  url: \"sqlite://db/x.sqlite3\"\n", project_dir: "/app")

    assert_equal "sqlite:///app/db/x.sqlite3", settings.url
  end

  def test_url_with_an_explicit_pool
    settings = parse("production:\n  url: \"sqlite::memory:\"\n  pool: 12\n")

    assert_equal 12, settings.pool
  end

  def test_separate_fields_become_connection_options
    settings = parse(<<~YAML)
      production:
        adapter: postgres
        host: db.local
        port: 5432
        database: shop
        username: app
        password: #{SECRET}
        pool: 3
    YAML

    assert_nil settings.url
    assert_equal({ adapter: "postgres", host: "db.local", port: 5432, database: "shop", username: "app",
                   password: SECRET }, settings.options)
    assert_equal 3, settings.pool
  end

  def test_url_with_fields_keeps_both_and_the_fields_as_options
    settings = parse("production:\n  url: \"postgres://h/x\"\n  password: #{SECRET}\n")

    assert_equal "postgres://h/x", settings.url
    assert_equal({ password: SECRET }, settings.options)
  end

  def test_pool_timeout_is_an_option_not_the_pool
    settings = parse("production:\n  url: \"sqlite::memory:\"\n  pool_timeout: 2.5\n")

    assert_equal({ pool_timeout: 2.5 }, settings.options)
    assert_equal 5, settings.pool
  end

  def test_prepared_statements_is_an_option_not_the_pool
    settings = parse("production:\n  url: \"sqlite::memory:\"\n  prepared_statements: false\n")

    assert_equal({ prepared_statements: false }, settings.options)
    assert_equal 5, settings.pool
  end

  def test_prepared_statements_must_be_true_or_false
    assert_config_error "#{PATH}: prepared_statements must be true or false",
                        "production:\n  url: \"sqlite::memory:\"\n  prepared_statements: \"no\"\n"
  end

  def test_postgres_keys_reach_the_options
    text = <<~YAML
      production:
        adapter: postgres
        sslmode: require
        sslrootcert: /ca.pem
        connect_timeout: 5
        search_path: [public, app]
        encoding: utf8
        application_name: boto
    YAML

    assert_equal({ adapter: "postgres", sslmode: "require", sslrootcert: "/ca.pem", connect_timeout: 5,
                   search_path: %w[public app], encoding: "utf8", application_name: "boto" },
                 parse(text).options)
  end

  def test_driver_options_must_be_a_hash
    assert_config_error "#{PATH}: driver_options must be a Hash",
                        "production:\n  adapter: postgres\n  driver_options: [a]\n"
  end

  def test_driver_options_hash_passes_as_it_came
    settings = parse("production:\n  adapter: postgres\n  driver_options:\n    connect_timeout: 3\n")

    assert_equal({ "connect_timeout" => 3 }, settings.options[:driver_options])
  end

  def test_mysql_adapter_is_refused
    %w[mysql mysql2 trilogy].each do |adapter|
      assert_config_error "#{PATH}: MySQL is not supported since Boto 3.0: use SQLite or PostgreSQL",
                          "production:\n  adapter: #{adapter}\n  database: shop\n"
    end
  end

  def test_mysql_url_is_refused
    assert_config_error "#{PATH}: MySQL is not supported since Boto 3.0: use SQLite or PostgreSQL",
                        "production:\n  url: \"mysql2://h/shop\"\n"
  end

  def test_erb_sees_the_project_env
    settings = parse("production:\n  url: '<%= env.fetch(\"SHOP_URL\") %>'\n", env: { "SHOP_URL" => "sqlite::memory:" })

    assert_equal "sqlite::memory:", settings.url
  end

  def test_missing_environment_is_an_error
    assert_config_error %(#{PATH}: no "production" environment), "test:\n  url: \"sqlite::memory:\"\n"
  end

  def test_an_empty_file_has_no_environment
    assert_config_error %(#{PATH}: no "production" environment), ""
  end

  def test_user_gets_a_hint_to_use_username
    assert_config_error %(#{PATH}: unknown key "user" (use username)), "production:\n  adapter: sqlite\n  user: app\n"
  end

  def test_unknown_keys_are_named_without_their_values
    error = assert_raises(Boto::Database::ConfigFile::Error) do
      parse("production:\n  adapter: sqlite\n  hots: #{SECRET}\n  poll: 1\n")
    end

    assert_equal %(#{PATH}: unknown key "hots", "poll"), error.message
    refute_includes error.message, SECRET
  end

  def test_fields_need_an_adapter
    assert_config_error "#{PATH}: adapter is required when there is no url", "production:\n  host: db.local\n"
  end

  def test_pool_must_be_a_positive_integer
    ["0", "-1", "'3'", "2.5"].each do |value|
      assert_config_error "#{PATH}: pool must be a positive Integer",
                          "production:\n  url: \"sqlite::memory:\"\n  pool: #{value}\n"
    end
  end

  def test_port_must_be_a_positive_integer_or_a_string
    ["0", "-1", "''"].each do |value|
      assert_config_error "#{PATH}: port must be a positive Integer or a non-empty String",
                          "production:\n  adapter: postgres\n  port: #{value}\n"
    end
  end

  def test_port_accepts_a_string
    assert_equal "5432", parse("production:\n  adapter: postgres\n  port: '5432'\n").options[:port]
  end

  def test_timeouts_must_be_positive_numbers
    %w[pool_timeout connect_timeout].each do |key|
      assert_config_error "#{PATH}: #{key} must be a positive number",
                          "production:\n  adapter: postgres\n  #{key}: 0\n"
    end
  end

  def test_url_must_be_a_non_empty_string
    assert_config_error "#{PATH}: url must be a non-empty String", "production:\n  url: '  '\n"
  end

  def test_a_missing_erb_variable_names_the_variable
    error = assert_raises(Boto::Database::ConfigFile::Error) do
      parse("production:\n  url: '<%= env.fetch(\"SHOP_URL\") %>'\n")
    end

    assert_includes error.message, "SHOP_URL"
    assert_nil error.cause
  end

  def test_a_missing_variable_of_another_environment_does_not_break_this_one
    text = "development:\n  url: 'sqlite::memory:'\nproduction:\n  url: '<%= env.fetch(\"SHOP_URL\") %>'\n"
    settings = Boto::Database::ConfigFile.parse(text, path: PATH, env_name: "development", env: Boto::Env.new({}))

    refute_nil settings
  end

  def test_invalid_yaml_is_reported_without_the_text
    error = assert_raises(Boto::Database::ConfigFile::Error) { parse("production: [\n  url: #{SECRET}") }

    assert_equal "#{PATH}: could not be parsed (Psych::SyntaxError)", error.message
    refute_includes error.message, SECRET
  end

  def test_yaml_aliases_are_not_allowed
    assert_config_error "#{PATH}: could not be parsed (Psych::AliasesNotEnabled)",
                        "base: &b\n  url: x\nproduction: *b\n"
  end

  def test_load_reads_the_file
    Dir.mktmpdir do |dir|
      path = File.join(dir, "database.yml")
      File.write(path, "production:\n  url: \"sqlite::memory:\"\n")

      settings = Boto::Database::ConfigFile.load(path, env_name: "production", env: {})

      assert_equal "sqlite::memory:", settings.url
    end
  end

  def test_credentials_fill_the_block
    credentials = Boto::Credentials.new({ database: { password: SECRET } }, project: "shop")
    settings = parse("production:\n  url: \"sqlite::memory:\"\n  password: <%= credentials.fetch(:database, :password) %>\n",
                     credentials: credentials)

    assert_equal({ password: SECRET }, settings.options)
  end

  def test_a_missing_credential_of_the_chosen_block_fails_with_its_path
    assert_config_error "#{PATH}: credentials key not found: database.password",
                        "production:\n  password: <%= credentials.fetch(:database, :password) %>\n",
                        credentials: Boto::Credentials.empty(project: "shop")
  end

  def test_a_missing_credential_inside_driver_options_fails_with_its_path
    assert_config_error "#{PATH}: credentials key not found: pg.keepalives",
                        "production:\n  url: \"sqlite::memory:\"\n  driver_options:\n    " \
                        "keepalives: <%= credentials.fetch(:pg, :keepalives) %>\n",
                        credentials: Boto::Credentials.empty(project: "shop")
  end

  def test_a_missing_credential_of_another_environment_does_not_break_this_one
    text = "development:\n  url: 'sqlite::memory:'\nproduction:\n  password: <%= credentials.fetch(:database, :password) %>\n"
    settings = parse(text, env_name: "development", credentials: Boto::Credentials.empty(project: "shop"))

    assert_equal "sqlite::memory:", settings.url
  end

  def test_dig_of_a_missing_path_is_nil_without_failing
    settings = parse("production:\n  url: \"sqlite::memory:\"\n  password: <%= credentials.dig(:database, :password) %>\n",
                     credentials: Boto::Credentials.empty(project: "shop"))

    assert_nil settings.options[:password]
  end

  def test_a_missing_master_key_fails_only_in_the_chosen_block
    credentials = Boto::Credentials.missing_key(project: "shop", message: "no key")
    text = "development:\n  url: 'sqlite::memory:'\nproduction:\n  password: <%= credentials.fetch(:database, :password) %>\n"

    assert_equal "sqlite::memory:", parse(text, env_name: "development", credentials: credentials).url
    assert_config_error "#{PATH}: credentials master key not found", text, credentials: credentials
  end
end
