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
        refute_predicate LifecycleOnly.new(env_name: "test"), :handles_requests?
        assert_predicate Halter.new(env_name: "test"), :handles_requests?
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

      # Wraps every other plugin of the stack, and records the plugins it saw at boot.
      class Watcher < Boto::Plugin
        def call(env, app) = app.call(env)

        def wrap_plugin(plugin, app)
          watched << plugin
          lambda do |env|
            env[:trail] << :watched
            plugin.call(env, app)
          end
        end

        def watched = @watched ||= []
      end

      def test_wrapper_builds_each_plugin_in_order
        watcher = Watcher.new(env_name: "test")
        env = { trail: [] }
        inner = lambda do |inner_env|
          inner_env[:trail] << :inner
          [200, {}, ["ok"]]
        end
        app = Boto::Plugin::Stack.build([recorder(:first), recorder(:second)], inner, wrapper: watcher)

        assert_equal 200, app.call(env).first
        assert_equal %i[watched first watched second inner], env[:trail]
        assert_equal 2, watcher.watched.size
      end

      def test_wrapper_does_not_wrap_itself
        watcher = Watcher.new(env_name: "test")
        env = { trail: [] }
        inner = ->(inner_env) { inner_env[:trail] << :inner }
        app = Boto::Plugin::Stack.build([watcher, recorder(:only)], inner, wrapper: watcher)

        app.call(env)

        assert_equal 1, watcher.watched.size
        assert_equal %i[watched only inner], env[:trail]
      end

      class Passing
        def initialize(app) = @app = app

        def call(env) = @app.call(env)
      end

      # Records the plugins it is given and runs each one as is.
      class RecordingWrapper
        def seen = @seen ||= []

        def wrap_plugin(plugin, app)
          seen << plugin
          app
        end
      end

      def test_wrapper_receives_a_rack_middleware
        wrapper = RecordingWrapper.new
        rack = Boto::Plugin::RackMiddleware.new(env_name: "test", middleware: Passing)
        inner = ->(_env) { [200, {}, ["ok"]] }

        assert_equal 200, Boto::Plugin::Stack.build([rack], inner, wrapper: wrapper).call({}).first
        assert_equal [rack], wrapper.seen
      end

      def test_without_wrapper_the_stack_is_the_same_as_before
        env = { trail: [] }
        inner = ->(inner_env) { inner_env[:trail] << :inner }
        app = Boto::Plugin::Stack.build([recorder(:first)], inner, wrapper: nil)

        app.call(env)

        assert_equal %i[first inner], env[:trail]
      end

      def test_error_of_a_wrapped_plugin_is_answered_by_the_error_boundary
        watcher = Watcher.new(env_name: "test")
        app = Boto::Plugin::Stack.build([Raiser.new(env_name: "test")], ->(_env) { flunk },
                                        on_error: ON_ERROR, wrapper: watcher)

        assert_equal [403, {}, ["no"]], app.call({ trail: [] })
      end

      private

      def recorder(label)
        Recorder.new(env_name: "test", label: label)
      end
    end
  end
end
