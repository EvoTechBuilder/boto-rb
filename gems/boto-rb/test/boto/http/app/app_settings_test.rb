# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"
require "json"
require "support/app_fixtures"
require "support/app_helpers"

module Boto
  class AppSettingsTest < Minitest::Test
    include AppHelpers

    private

    def test_services_are_empty_and_frozen_by_default
      assert_empty app.services
      assert_predicate app.services, :frozen?
    end

    def test_services_are_kept_as_a_frozen_copy
      services = { "catalogo" => app }
      gateway = Boto::App.new(namespace: AppTestShop, error_output: @error_output, services: services)

      assert_equal services, gateway.services
      assert_predicate gateway.services, :frozen?
      refute_same services, gateway.services
    end

    def test_port_and_env_are_nil_by_default
      assert_nil app.port
      assert_nil app.env
    end

    def test_port_and_env_are_the_ones_given
      env = Boto::Env.new({ "PORT" => "4101" })
      built = Boto::App.new(namespace: AppTestShop, error_output: @error_output, port: 4101, env: env)

      assert_equal 4101, built.port
      assert_same env, built.env
    end
  end
end
