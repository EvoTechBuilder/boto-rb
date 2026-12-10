# frozen_string_literal: true

require "test_helper"

class Boto::Web::EndpointInvokerTest < Minitest::Test
  # Keeps the arguments of the call it gets, as the app's builder does with the request's env.
  class Builder
    attr_reader :calls

    def initialize = @calls = []

    def invoke(klass, env, **params)
      @calls << [klass, env, params]
      :answer
    end
  end

  class ListEndpoint < Boto::Endpoint
    get "/items"
  end

  def test_call_runs_the_endpoint_with_the_request_env_and_the_params
    builder = Builder.new
    env = { "PATH_INFO" => "/products" }

    assert_equal :answer, Boto::Web::EndpointInvoker.new(builder, env).call(ListEndpoint, page: 2)
    assert_equal [[ListEndpoint, env, { page: 2 }]], builder.calls
  end

  def test_a_page_has_no_commands_and_its_browser_refuses_them
    invoker = Boto::Web::EndpointInvoker.new(Builder.new, { "PATH_INFO" => "/cart" })

    assert_same Boto::Web::Browser::NO_QUEUED, invoker.commands
    assert_raises(ArgumentError) { invoker.browser.copy("BLACK10") }
  end

  def test_an_action_answers_the_commands_its_browser_queued
    envelope = { "kind" => "action" }
    invoker = Boto::Web::EndpointInvoker.new(Builder.new, {}, envelope:)

    invoker.browser.copy("BLACK10")

    assert_equal [["copy", "BLACK10"]], invoker.commands
  end

  def test_csrf_token_is_nil_without_the_sessions_plugin
    invoker = Boto::Web::EndpointInvoker.new(Builder.new, { "PATH_INFO" => "/cart" })

    assert_nil invoker.csrf_token
  end

  def test_csrf_token_is_the_session_token_and_is_the_same_object_each_time
    env = { Boto::Plugins::Sessions::SESSION_ENV => {} }
    invoker = Boto::Web::EndpointInvoker.new(Builder.new, env)
    token = invoker.csrf_token

    assert Boto::Plugins::Csrf.valid?(env, token)
    assert_same token, invoker.csrf_token
  end
end
