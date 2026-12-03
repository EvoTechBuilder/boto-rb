# frozen_string_literal: true

require "test_helper"

module AppTestQuery
  class UserSchema < Boto::Schema
    field :id, Integer
    field :name, String
  end

  class SearchSchema < Boto::Schema
    field :name, String, min: 1
  end

  class Search < Boto::Endpoint
    query "/users/search"
    body SearchSchema
    returns [UserSchema]
    def call(body:) = [{ id: 1, name: body.name }]
  end

  module Items
    class Index < Boto::Endpoint
      get "/items"
      def call = { source: "get" }
    end

    class Lookup < Boto::Endpoint
      query "/items"
      def call = { source: "query" }
    end
  end
end

module AppTestCatalog
  class ProductShow < Boto::Endpoint
    get "/products/:id"
    param :id, Boto::Uuid
    def call(id:) = { id: }
  end

  class PriceIndex < Boto::Endpoint
    get "/prices"
    param :amount, BigDecimal
    def call(amount:) = { amount: amount.to_s("F") }
  end

  class DocumentCreate < Boto::Endpoint
    post "/documents"
    param :meta, Boto::Json
    def call(meta:) = { kind: meta.class.name }
  end
end

module AppTestShop
  module Users
    class Show < Boto::Endpoint
      get "/users/:id"
      param :id, Integer
      def call(id:) = id == 404 ? not_found : { id: }
    end

    class Create < Boto::Endpoint
      post "/users"
      status 201
      param :name, String
      param :admin, Boto::Boolean, default: false
      def call(name:, admin:) = { name:, admin: }
    end

    class Destroy < Boto::Endpoint
      delete "/users/:id"
      param :id, Integer
      def call(id:) = nil
    end
  end

  class Boom < Boto::Endpoint
    get "/boom"
    def call = raise("kaboom")
  end

  class Todo < Boto::Endpoint
    get "/todo"
    def call = raise(NotImplementedError, "AppTestShop::Todo#call")
  end

  class Search < Boto::Endpoint
    get "/search"
    param :q, String
    param :page, Integer, default: 1
    def call(q:, page:) = { q:, page: }
  end
end

module AppTestUndeclared
  class Item < Boto::Endpoint
    get "/items/:id"
    def call(id:) = { id: }
  end
end

module AppTestDuplicate
  class First < Boto::Endpoint
    get "/same"
    def call = {}
  end

  class Second < Boto::Endpoint
    get "/same"
    def call = {}
  end
end

module AppTestSchemas
  class AddressSchema < Boto::Schema
    field :zip, String, pattern: /\A\d{5}\z/
  end

  class UserInputSchema < Boto::Schema
    field :name, String, min: 1
    field :address, AddressSchema, required: false
  end

  class UserSchema < Boto::Schema
    field :id, Integer
    field :name, String
  end

  User = Struct.new(:id, :name, :password_hash)

  module Users
    class Create < Boto::Endpoint
      post "/users"
      status 201
      body AppTestSchemas::UserInputSchema
      returns AppTestSchemas::UserSchema
      param :notify, Boto::Boolean, default: false
      def call(body:, notify:) = AppTestSchemas::User.new(1, body.name, "secret")
    end

    class Index < Boto::Endpoint
      get "/users"
      returns [AppTestSchemas::UserSchema]
      def call = [AppTestSchemas::User.new(1, "Ana", "x"), { id: 2, name: "Bia" }]
    end

    class Broken < Boto::Endpoint
      get "/broken"
      returns AppTestSchemas::UserSchema
      def call = { id: 1 }
    end
  end
end

module AppTestBodyConflict
  class Create < Boto::Endpoint
    post "/conflict"
    body AppTestSchemas::UserInputSchema
    param :body, String
    def call(body:) = nil
  end
end

module AppTestCustomDoc
  class Doc < Boto::Endpoint
    get "/openapi.json"
    def call = { custom: true }
  end
end
