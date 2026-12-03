# frozen_string_literal: true

require "test_helper"

module OpenAPITestShop
  class AddressSchema < Boto::Schema
    field :street, String
    field :zip, String
  end

  class UserInputSchema < Boto::Schema
    field :name, String
    field :address, AddressSchema
  end

  class UserSchema < Boto::Schema
    field :id, Integer
    field :name, String
  end

  module Users
    class Show < Boto::Endpoint
      get "/users/:id"
      param :id, Integer
      returns UserSchema
      summary "Fetch one user"
    end

    class Index < Boto::Endpoint
      get "/users"
      param :page, Integer, min: 1, default: 1
      param :ids, [Integer], required: false
      returns [UserSchema]
    end

    class Create < Boto::Endpoint
      post "/users"
      status 201
      body UserInputSchema
      returns UserSchema
      errors 409
    end

    class Destroy < Boto::Endpoint
      delete "/users/:id"
      param :id, Integer
      status 204
    end
  end

  class Health < Boto::Endpoint
    get "/health"
  end
end

# Two schemas whose schema_name is the same ("ShopUserSchema"): the first namespace segment is dropped.
module OpenAPITestLeft
  module Shop
    class UserSchema < Boto::Schema
      field :id, Integer
    end
  end
end

module OpenAPITestRight
  module Shop
    class UserSchema < Boto::Schema
      field :name, String
    end
  end
end

module OpenAPITestDup
  class Left < Boto::Endpoint
    get "/left"
    returns OpenAPITestLeft::Shop::UserSchema
  end

  class Right < Boto::Endpoint
    get "/right"
    returns OpenAPITestRight::Shop::UserSchema
  end
end

module OpenAPITestCycle
  class Parent < Boto::Schema; end

  class Child < Boto::Schema
    field :parent, Parent
  end

  class Parent
    field :child, Child
  end

  class Ping < Boto::Endpoint
    get "/ping"
    returns Parent
  end
end

# Defined without the DSL's `query` so the test only depends on define_route's existing contract.
module OpenAPITestQuery
  Search = Class.new(Boto::Endpoint) do
    query "/users/search"
    body OpenAPITestShop::UserInputSchema
    returns [OpenAPITestShop::UserSchema]
  end
end

module OpenAPIFakes
  module Strategies
    class Bearer
      def security_scheme = { "type" => "http", "scheme" => "bearer" }
    end

    class ApiKey
      def security_scheme = { "type" => "apiKey", "in" => "header", "name" => "X-API-Key" }
    end
  end

  # Stands in for the real :auth plugin, so the core test does not depend on boto-rb-security.
  class Auth < Boto::Plugin
    scope :endpoint

    attr_reader :strategy

    private

    def configure
      @strategy = Strategies::Bearer.new
    end
  end
end

module OpenAPITestSecured
  class Me < Boto::Endpoint
    get "/me"
    returns OpenAPITestShop::UserSchema
  end

  class Status < Boto::Endpoint
    get "/status"
    skip :auth
  end
end

module OpenAPIFakes
  # Stands in for boto-rb-security's :rate_limit, which declares 429 for the endpoints it guards.
  class RateLimit < Boto::Plugin
    scope :endpoint

    def error_statuses = [429]
  end
end

module OpenAPITestGuarded
  class Guarded < Boto::Endpoint
    get "/guarded"
  end

  class Exempt < Boto::Endpoint
    get "/exempt"
    skip :rate_limit
  end

  class Declared < Boto::Endpoint
    get "/declared"
    errors 429
  end
end

module OpenAPITestTypes
  class Product < Boto::Endpoint
    get "/products/:id"
    param :id, Boto::Uuid
    param :price, BigDecimal, required: false
    param :meta, Boto::Json, required: false
  end
end

module OpenAPITestReserved
  class Problem < Boto::Schema
    field :code, String
  end

  class Fail < Boto::Endpoint
    get "/fail"
    returns OpenAPITestReserved::Problem
    def call = { code: "x" }
  end
end
