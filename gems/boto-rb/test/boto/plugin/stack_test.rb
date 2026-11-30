# frozen_string_literal: true

require "test_helper"

module Boto
  class Plugin
    class StackTest < Minitest::Test
      class Recorder < Boto::Plugin
        def call(env, app)
          env[:trail] << @label
          app.call(env)
        end

        private

        def configure(label:)
          @label = label
        end
      end

      class Halter < Boto::Plugin
        def call(_env, _app)
          [403, {}, ["halted"]]
        end
      end

      class LifecycleOnly < Boto::Plugin
        def start = nil
      end

      def test_lifecycle_only_plugins_stay_out_of_the_stack
        inner = ->(_env) { [200, {}, ["ok"]] }

        assert_same inner, Boto::Plugin::Stack.build([LifecycleOnly.new(env_name: "test")], inner)
        refute LifecycleOnly.new(env_name: "test").handles_requests?
        assert Halter.new(env_name: "test").handles_requests?
      end

      def test_empty_list_returns_the_inner_app
        inner = ->(_env) { [200, {}, ["ok"]] }

        assert_same inner, Boto::Plugin::Stack.build([], inner)
      end

      def test_first_plugin_is_the_outermost
        env = { trail: [] }
        inner = lambda do |inner_env|
          inner_env[:trail] << :inner
          [200, {}, ["ok"]]
        end
        app = Boto::Plugin::Stack.build([recorder(:first), recorder(:second)], inner)

        status, _headers, body = app.call(env)

        assert_equal %i[first second inner], env[:trail]
        assert_equal 200, status
        assert_equal ["ok"], body
      end

      def test_plugin_returning_a_response_stops_the_chain
        env = { trail: [] }
        inner = ->(_env) { flunk "inner app must not run" }
        app = Boto::Plugin::Stack.build([recorder(:before), Halter.new(env_name: "test"), recorder(:after)], inner)

        status, _headers, _body = app.call(env)

        assert_equal 403, status
        assert_equal [:before], env[:trail]
      end

      class Raiser < Boto::Plugin
        def call(_env, _app) = raise(Boto::Error::Forbidden, "no")
      end

      class Seer < Boto::Plugin
        def call(env, app)
          status, headers, body = app.call(env)
          [status, headers.merge("x-seen" => status.to_s), body]
        end
      end

      ON_ERROR = ->(error) { [error.is_a?(Boto::Error) ? error.status : 500, {}, [error.message]] }

      def test_with_on_error_a_raising_plugin_answers_through_the_handler
        app = Boto::Plugin::Stack.build([Raiser.new(env_name: "test")], ->(_env) { flunk }, on_error: ON_ERROR)

        assert_equal [403, {}, ["no"]], app.call({})
      end

      def test_with_on_error_the_outer_plugin_sees_the_response_of_an_inner_error
        inner = ->(_env) { raise "boom" }
        app = Boto::Plugin::Stack.build([Seer.new(env_name: "test")], inner, on_error: ON_ERROR)

        assert_equal "500", app.call({})[1]["x-seen"]
      end

      def test_without_on_error_the_error_goes_up
        app = Boto::Plugin::Stack.build([Raiser.new(env_name: "test")], ->(_env) { flunk })

        assert_raises(Boto::Error::Forbidden) { app.call({}) }
      end

      private

      def recorder(label)
        Recorder.new(env_name: "test", label: label)
      end
    end
  end
end
