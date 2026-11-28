# frozen_string_literal: true

require "test_helper"
require "tmpdir"

class ConfigFileTest < Minitest::Test
  PATH = "/app/config/database.yml"
  SECRET = "s3cret"

  def parse(text, env_name: "production", env: {})
    Boto::Database::ConfigFile.parse(text, path: PATH, env_name: env_name, env: env)
  end

  def assert_config_error(message, text, **options)
    error = assert_raises(Boto::Database::ConfigFile::Error) { parse(text, **options) }

    assert_equal message, error.message
  end

  def test_url_with_the_default_pool
    settings = parse("production:\n  url: \"sqlite::memory:\"\n")

    assert_equal "sqlite::memory:", settings.target
    assert_equal 5, settings.pool
  end

  def test_relative_sqlite_url_is_anchored_to_the_project_dir
    settings = Boto::Database::ConfigFile.parse("production:\n  url: \"sqlite://db/x.sqlite3\"\n",
                                                path: PATH, env_name: "production", env: {}, project_dir: "/app")

    assert_equal "sqlite:///app/db/x.sqlite3", settings.target
  end

  def test_url_with_an_explicit_pool
    settings = parse("production:\n  url: \"sqlite::memory:\"\n  pool: 12\n")

    assert_equal 12, settings.pool
  end

  def test_separate_fields_become_sequel_options
    settings = parse(<<~YAML)
      production:
        adapter: postgres
        host: db.local
        port: 5432
        database: shop
        user: app
        password: #{SECRET}
        pool: 3
    YAML

    assert_equal({ adapter: "postgres", host: "db.local", port: 5432, database: "shop", user: "app",
                   password: SECRET }, settings.target)
    assert_equal 3, settings.pool
  end

  def test_erb_sees_the_project_env
    settings = parse("production:\n  url: '<%= env.fetch(\"SHOP_URL\") %>'\n", env: { "SHOP_URL" => "sqlite::memory:" })

    assert_equal "sqlite::memory:", settings.target
  end

  def test_missing_environment_is_an_error
    assert_config_error %(#{PATH}: no "production" environment), "test:\n  url: \"sqlite::memory:\"\n"
  end

  def test_an_empty_file_has_no_environment
    assert_config_error %(#{PATH}: no "production" environment), ""
  end

  def test_url_and_fields_cannot_be_mixed_and_the_message_has_no_values
    text = "production:\n  url: postgres://app:#{SECRET}@h/x\n  password: #{SECRET}\n"

    error = assert_raises(Boto::Database::ConfigFile::Error) { parse(text) }

    assert_equal %(#{PATH}: url cannot be combined with "password"), error.message
    refute_includes error.message, SECRET
  end

  def test_unknown_keys_are_named
    assert_config_error %(#{PATH}: unknown key "hots", "poll"), "production:\n  adapter: sqlite\n  hots: x\n  poll: 1\n"
  end

  def test_fields_need_an_adapter
    assert_config_error "#{PATH}: adapter is required when there is no url", "production:\n  host: db.local\n"
  end

  def test_pool_must_be_a_positive_integer
    ["0", "-1", "'3'", "2.5"].each do |value|
      assert_config_error "#{PATH}: pool must be a positive Integer", "production:\n  url: \"sqlite::memory:\"\n  pool: #{value}\n"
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
    assert_config_error "#{PATH}: could not be parsed (Psych::AliasesNotEnabled)", "base: &b\n  url: x\nproduction: *b\n"
  end

  def test_load_reads_the_file
    Dir.mktmpdir do |dir|
      path = File.join(dir, "database.yml")
      File.write(path, "production:\n  url: \"sqlite::memory:\"\n")

      settings = Boto::Database::ConfigFile.load(path, env_name: "production", env: {})

      assert_equal "sqlite::memory:", settings.target
    end
  end
end
