# frozen_string_literal: true

require "test_helper"

class Boto::ProjectContextTest < Minitest::Test
  class Auth < Boto::Plugin; end

  def test_context_is_frozen_and_exposes_its_fields
    env = Boto::Env.new({ "FRONTEND_URL" => "https://loja.test" })

    context = Boto::ProjectContext.new(name: "orders", env_name: "test", env: env)

    assert_predicate context, :frozen?
    assert_equal ["orders", "test", env], [context.name, context.env_name, context.env]
  end

  def test_plugin_finds_the_declared_instance_by_name
    auth = Auth.new(env_name: "test")
    context = Boto::ProjectContext.new(name: "orders", env_name: "test", env: nil, plugins: [auth])

    assert_same auth, context.plugin(:auth)
    assert_same auth, context.plugin("auth")
    assert_nil context.plugin(:cors)
  end

  def test_plugin_is_nil_without_plugins
    context = Boto::ProjectContext.new(name: "orders", env_name: "test", env: nil)

    assert_nil context.plugin(:auth)
    assert_equal [], context.plugins
  end

  def test_plugins_are_frozen
    context = Boto::ProjectContext.new(name: "orders", env_name: "test", env: nil,
                                       plugins: [Auth.new(env_name: "test")])

    assert_predicate context.plugins, :frozen?
  end
end
