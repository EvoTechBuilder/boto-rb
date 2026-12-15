# frozen_string_literal: true

require "test_helper"

module Boto
  class CredentialsTest < Minitest::Test
    SECRET = "s3cret"

    def setup
      @credentials = Credentials.new({ "aws" => { "key" => SECRET, "tags" => ["a"] }, "flag" => nil },
                                     project: "pedidos")
    end

    def test_fetch_returns_the_value_by_path
      assert_equal SECRET, @credentials.fetch(:aws, :key)
      assert_equal SECRET, @credentials.fetch("aws", "key")
      assert_nil @credentials.fetch(:flag)
    end

    def test_fetch_missing_path_raises_key_error_with_path_and_no_values
      error = assert_raises(KeyError) { @credentials.fetch(:aws, :secret) }

      assert_equal "credentials: missing pedidos aws.secret", error.message
      refute_includes error.message, SECRET
    end

    def test_dig_and_brackets_return_nil_when_missing
      assert_equal SECRET, @credentials.dig(:aws, :key)
      assert_nil @credentials.dig(:aws, :nope, :deeper)
      assert_nil @credentials[:nope]
      assert_equal "a", @credentials[:aws][:tags].first
    end

    def test_to_h_is_a_deep_unfrozen_copy
      copy = @credentials.to_h

      assert_equal({ aws: { key: SECRET, tags: ["a"] }, flag: nil }, copy)
      refute_predicate copy, :frozen?
      refute_predicate copy[:aws], :frozen?
      copy[:aws][:key] << "x"
      assert_equal SECRET, @credentials.fetch(:aws, :key)
    end

    def test_data_is_deep_frozen
      assert_predicate @credentials.fetch(:aws), :frozen?
      assert_predicate @credentials.fetch(:aws, :key), :frozen?
      assert_predicate @credentials.fetch(:aws, :tags), :frozen?
    end

    def test_input_hash_is_copied
      source = { "a" => { "b" => "c" } }
      credentials = Credentials.new(source, project: "x")
      source["a"]["b"] = "changed"

      assert_equal "c", credentials.fetch(:a, :b)
    end

    def test_inspect_and_to_s_show_only_keys
      assert_equal "#<Boto::Credentials pedidos keys=[:aws, :flag]>", @credentials.inspect
      assert_equal @credentials.inspect, @credentials.to_s
      refute_includes @credentials.inspect, SECRET
    end

    def test_empty_raises_key_error_with_the_hint
      credentials = Credentials.empty(project: "pedidos")

      error = assert_raises(KeyError) { credentials.fetch(:aws, :key) }
      assert_equal "credentials: missing pedidos aws.key (run boto credentials edit pedidos)", error.message
      assert_nil credentials.dig(:aws, :key)
      assert_predicate credentials, :empty?
    end

    def test_missing_key_raises_missing_key_on_every_read
      credentials = Credentials.missing_key(project: "pedidos", message: "pedidos: needs the key")

      assert_raises(Credentials::MissingKey) { credentials.fetch(:aws) }
      assert_raises(Credentials::MissingKey) { credentials.dig(:aws) }
      assert_raises(Credentials::MissingKey) { credentials[:aws] }
      assert_raises(Credentials::MissingKey) { credentials.to_h }
      error = assert_raises(Credentials::MissingKey) { credentials.fetch(:aws) }
      assert_equal "pedidos: needs the key", error.message
    end

    def test_missing_key_inspect_does_not_raise
      credentials = Credentials.missing_key(project: "pedidos", message: "pedidos: needs the key")

      assert_equal "#<Boto::Credentials pedidos keys=[]>", credentials.inspect
    end
  end
end
