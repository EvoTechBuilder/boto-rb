# frozen_string_literal: true

require "test_helper"
require "rack/mock_request"

module MiddlewareTestMiddlewares
  class Raiser < Boto::Middleware
    def call(_env) = raise(Boto::Error::Forbidden, "no")
  end

  class Breaker < Boto::Middleware
    def call(_env) = raise("boom")
  end

  class StatusSeer < Boto::Middleware
    def call(env)
      status, headers, body = call_next(env)
      [status, headers.merge("x-seen" => status.to_s), body]
    end
  end

  class Recorder < Boto::Middleware
    def call(env)
      env[:order] << @label
      call_next(env)
    end

    private

    def configure(label:)
      @label = label
    end
  end

  class HeaderAdder < Boto::Middleware
    def call(env)
      status, headers, body = call_next(env)
      [status, headers.merge("x-added" => "yes"), body]
    end
  end

  class Tagged < Boto::Middleware
    def call(env)
      env[:tag] = @tag
      call_next(env)
    end

    private

    def configure(tag:)
      @tag = tag
    end
  end

  class Parallel < Boto::Middleware
    def pair = concurrently(-> { :a }, -> { :b })
  end

  class Strict < Boto::Middleware
    def call(env) = call_next(env)

    private

    def configure(tag:)
      raise ArgumentError, "tag must be a String" unless tag.is_a?(String)
    end
  end

  class RequestReader < Boto::Middleware
    def call(env)
      env[:requests] = [request(env), request(env)]
      call_next(env)
    end
  end
end

module Boto
  class MiddlewareTest < Minitest::Test
    OK = [200, {}, ["ok"]].freeze

    def setup
      @inner = ->(_env) { OK }
    end

    def test_base_call_passes_through_inner_triple
      assert_same OK, Boto::Middleware.new(@inner).call({})
    end

    def test_call_next_returns_inner_triple_and_inner_sees_env_changes
      seen = nil
      inner = lambda do |env|
        seen = env[:marker]
        OK
      end
      middleware = Class.new(Boto::Middleware) do
        def call(env)
          env[:marker] = :set
          call_next(env)
        end
      end

      assert_same OK, middleware.new(inner).call({})
      assert_equal :set, seen
    end

    def test_subclass_can_change_the_response
      response = MiddlewareTestMiddlewares::HeaderAdder.new(@inner).call({})

      assert_equal "yes", response[1]["x-added"]
      assert_equal 200, response[0]
    end

    def test_request_reads_the_same_env
      env = Rack::MockRequest.env_for("/users", method: "GET")
      reader = Class.new(Boto::Middleware) do
        def call(env)
          [200, { "x-path" => request(env).path, "x-get" => request(env).get?.to_s }, []]
        end
      end

      response = reader.new(@inner).call(env)

      assert_equal "/users", response[1]["x-path"]
      assert_equal "true", response[1]["x-get"]
    end

    def test_request_is_not_memoized
      env = Rack::MockRequest.env_for("/")
      middleware = MiddlewareTestMiddlewares::RequestReader.new(@inner)
      middleware.call(env)
      first, second = env[:requests]

      refute_same first, second
    end

    def test_subclass_receives_options_in_configure
      env = {}
      MiddlewareTestMiddlewares::Tagged.new(@inner, tag: "x").call(env)

      assert_equal "x", env[:tag]
    end

    def test_subclass_requires_its_options
      assert_raises(ArgumentError) { MiddlewareTestMiddlewares::Tagged.new(@inner) }
    end

    def test_invalid_option_fails_at_new
      assert_raises(ArgumentError) { MiddlewareTestMiddlewares::Strict.new(@inner, tag: 1) }
    end

    def test_chain_puts_first_declaration_outermost
      order = []
      declarations = [
        [MiddlewareTestMiddlewares::Recorder, { label: :a }],
        [MiddlewareTestMiddlewares::Recorder, { label: :b }]
      ]
      inner = lambda do |env|
        env[:order] << :inner
        OK
      end

      Boto::Middleware.chain(declarations, inner).call({ order: order })

      assert_equal %i[a b inner], order
    end

    def test_chain_passes_options_to_each_class
      env = {}
      declarations = [[MiddlewareTestMiddlewares::Tagged, { tag: "outer" }]]

      Boto::Middleware.chain(declarations, @inner).call(env)

      assert_equal "outer", env[:tag]
    end

    def test_chain_without_declarations_returns_inner
      assert_same @inner, Boto::Middleware.chain([], @inner)
    end

    ON_ERROR = ->(error) { [error.is_a?(Boto::Error) ? error.status : 500, {}, [error.message]] }

    def test_chain_with_on_error_gives_the_outer_middleware_the_response_of_an_inner_raise
      declarations = [[MiddlewareTestMiddlewares::StatusSeer, {}], [MiddlewareTestMiddlewares::Raiser, {}]]

      response = Boto::Middleware.chain(declarations, @inner, on_error: ON_ERROR).call({})

      assert_equal [403, "403"], [response[0], response[1]["x-seen"]]
    end

    def test_chain_with_on_error_converts_unexpected_errors_too
      declarations = [[MiddlewareTestMiddlewares::StatusSeer, {}], [MiddlewareTestMiddlewares::Breaker, {}]]

      response = Boto::Middleware.chain(declarations, @inner, on_error: ON_ERROR).call({})

      assert_equal "500", response[1]["x-seen"]
    end

    def test_chain_without_on_error_lets_the_error_go_up
      declarations = [[MiddlewareTestMiddlewares::StatusSeer, {}], [MiddlewareTestMiddlewares::Raiser, {}]]

      assert_raises(Boto::Error::Forbidden) { Boto::Middleware.chain(declarations, @inner).call({}) }
    end

    def test_concurrently_runs_the_callables_and_returns_their_results
      assert_equal %i[a b], MiddlewareTestMiddlewares::Parallel.new(@inner).pair
    end
  end
end
