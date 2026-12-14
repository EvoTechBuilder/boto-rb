# frozen_string_literal: true

require "boto"
require "boto/database"
require_relative "../../support/database"

# O db_repository num PostgreSQL de verdade (BOTO_TEST_POSTGRES_URL), com um pool do tamanho padrao.
# Sem o plugin :database: a conexao e registrada e o Repository preparado direto, como o plugin faria no boot.
module BenchDbRepositoryPostgres
  DB = BenchDatabase.connect(ENV.fetch("BOTO_TEST_POSTGRES_URL"))
  User = Data.define(:id, :name)

  class UserSchema < Boto::Schema
    field :id, Integer
    field :name, String
  end

  class UserRepository < Boto::Repository
    entity User
    table :users
  end

  class Show < Boto::Endpoint
    get "/users/:id"
    param :id, Integer
    returns UserSchema

    def call(id:) = UserRepository.find(id) || not_found("user not found")
  end
end

Boto::Database::Connections.register(BenchDbRepositoryPostgres, BenchDbRepositoryPostgres::DB)
BenchDbRepositoryPostgres::UserRepository.prepare!(BenchDbRepositoryPostgres::DB)
run Boto::App.new(namespace: BenchDbRepositoryPostgres, env_name: "production", error_output: $stderr)
