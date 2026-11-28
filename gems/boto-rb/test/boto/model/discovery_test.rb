# frozen_string_literal: true

require "test_helper"

module DiscoveryTestShop
  class Category < Boto::Model
    field :name, String
  end

  module Admin
    class User < Boto::Model
      field :email, String
    end
  end

  class Helper
  end
end

module Boto
  class DiscoveryTest < Minitest::Test
    def test_finds_the_models_of_the_namespace_and_its_nested_namespaces
      names = Model::Discovery.models_in(DiscoveryTestShop).map(&:name)

      assert_equal %w[DiscoveryTestShop::Admin::User DiscoveryTestShop::Category], names.sort
    end
  end
end
