# frozen_string_literal: true

require "test_helper"

module Boto
  class CredentialsEnvironmentsTest < Minitest::Test
    NAMES = %w[development test production].freeze

    def test_current_block_is_merged_deeply_over_common_keys
      hash = {
        "aws" => { "key" => "common", "region" => "us" },
        "production" => { "aws" => { "key" => "live" }, "stripe" => { "api_key" => "sk_live" } }
      }

      merged = Credentials::Environments.merge(hash, env_name: "production", names: NAMES)

      assert_equal({ "aws" => { "key" => "live", "region" => "us" }, "stripe" => { "api_key" => "sk_live" } }, merged)
    end

    def test_other_blocks_are_dropped
      hash = { "development" => { "a" => 1 }, "test" => { "b" => 2 }, "c" => 3 }

      assert_equal({ "c" => 3 }, Credentials::Environments.merge(hash, env_name: "production", names: NAMES))
    end

    def test_extra_name_counts_as_a_block
      hash = { "staging" => { "host" => "stg" }, "production" => { "host" => "prod" }, "common" => 1 }
      names = NAMES + ["staging"]

      assert_equal({ "host" => "stg", "common" => 1 },
                   Credentials::Environments.merge(hash, env_name: "staging", names:))
    end

    def test_non_mapping_block_raises_invalid_content
      error = assert_raises(Credentials::InvalidContent) do
        Credentials::Environments.merge({ "production" => "oops" }, env_name: "production", names: NAMES)
      end

      assert_equal "credentials: production must be a YAML mapping", error.message
    end
  end
end
