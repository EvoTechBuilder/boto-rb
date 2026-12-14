# frozen_string_literal: true

require "test_helper"

module Boto
  class YamlConfigTest < Minitest::Test
    SECRET = "s3cret"
    PATH = "/app/config/storage.yml"

    def load(text, env: {}, credentials: nil, env_name: "production")
      YamlConfig.load(text, env: env, credentials: credentials, env_name: env_name)
    end

    def check(block) = YamlConfig.check_block!(block, path: PATH)

    def test_load_returns_a_hash
      assert_equal({ "production" => { "url" => "x" } }, load("production:\n  url: x\n"))
    end

    def test_erb_sees_the_env_value
      data = load("production:\n  url: <%= env.fetch(\"SHOP_URL\") %>\n", env: { "SHOP_URL" => "http://s" })

      assert_equal "http://s", data.dig("production", "url")
    end

    def test_env_key_predicate_is_available_to_erb
      text = "production:\n  flag: <%= env.key?(\"SHOP_URL\") %>\n"

      assert_equal true, load(text, env: { "SHOP_URL" => "x" }).dig("production", "flag")
      assert_equal false, load(text).dig("production", "flag")
    end

    def test_missing_env_leaves_a_marker_that_check_block_names
      block = load("production:\n  url: <%= env.fetch(\"SHOP_URL\") %>\n").fetch("production")
      error = assert_raises(YamlConfig::Error) { check(block) }

      assert_equal %(#{PATH}: key not found: "SHOP_URL"), error.message
    end

    def test_env_default_is_used_when_missing
      data = load("production:\n  url: <%= env.fetch(\"SHOP_URL\", \"fallback\") %>\n")

      assert_equal "fallback", data.dig("production", "url")
    end

    def test_missing_env_outside_the_checked_block_is_not_an_error
      block = load("development:\n  url: x\nproduction:\n  url: <%= env.fetch(\"SHOP_URL\") %>\n")
                .fetch("development")

      check(block)
      assert_equal "x", block["url"]
    end

    def test_env_name_is_available_to_erb
      data = load("<%= env_name %>:\n  url: <%= env_name %>\n", env_name: "production")

      assert_equal "production", data.dig("production", "url")
    end

    def test_credentials_fill_the_text
      credentials = Credentials.new({ database: { password: SECRET } }, project: "shop")
      data = load("production:\n  password: <%= credentials.fetch(:database, :password) %>\n", credentials: credentials)

      assert_equal SECRET, data.dig("production", "password")
    end

    def test_missing_credential_names_its_path_when_checked
      credentials = Credentials.empty(project: "shop")
      block = load("production:\n  password: <%= credentials.fetch(:database, :password) %>\n",
                   credentials: credentials).fetch("production")
      error = assert_raises(YamlConfig::Error) { check(block) }

      assert_equal "#{PATH}: credentials key not found: database.password", error.message
    end

    def test_dig_of_a_missing_path_is_nil
      credentials = Credentials.empty(project: "shop")
      data = load("production:\n  password: <%= credentials.dig(:database, :password) %>\n", credentials: credentials)

      assert_nil data.dig("production", "password")
    end

    def test_missing_master_key_names_the_master_key
      credentials = Credentials.missing_key(project: "shop", message: "no key")
      block = load("production:\n  password: <%= credentials.fetch(:database, :password) %>\n",
                   credentials: credentials).fetch("production")
      error = assert_raises(YamlConfig::Error) { check(block) }

      assert_equal "#{PATH}: credentials master key not found", error.message
    end

    def test_missing_marker_in_a_nested_hash_is_checked
      block = load("production:\n  options:\n    key: <%= env.fetch(\"SECRET_KEY\") %>\n").fetch("production")
      error = assert_raises(YamlConfig::Error) { check(block) }

      assert_includes error.message, "SECRET_KEY"
    end

    def test_yaml_aliases_are_not_allowed
      assert_raises(Psych::AliasesNotEnabled) { load("base: &b\n  url: x\nproduction: *b\n") }
    end

    def test_invalid_erb_raises_a_name_error_for_the_caller_to_name
      assert_raises(NameError) { load("production:\n  url: <%= unknown_thing %>\n") }
    end
  end
end
