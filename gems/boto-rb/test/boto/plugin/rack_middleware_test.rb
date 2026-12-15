# frozen_string_literal: true

require "test_helper"

module Boto
  class Plugin
    class RackMiddlewareTest < Minitest::Test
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

      # Records each build (app, positional args, options and block) in the log it gets as an option.
      class Spy
        def initialize(app, *args, log:, **options, &block)
          log << { app: app, args: args, options: options, block: block }
          @app = app
        end

        def call(env)
          env[:trail] << :spy
          @app.call(env)
        end
      end

      class Halting
        def initialize(_app); end

        def call(_env) = [418, {}, ["halted"]]
      end

      class Raising
        def initialize(_app); end

        def call(_env) = raise("boom")
      end

      class NoArguments
        def initialize; end

        def call(_env) = [200, {}, ["ok"]]
      end

      class Inert
        def initialize(_app); end
      end

      ON_ERROR = ->(error) { [500, {}, [error.message]] }

      def test_is_a_global_plugin_that_handles_requests
        rack = build_rack(Spy, options: { log: [] })

        assert_equal :global, RackMiddleware.scope
        assert_predicate rack, :handles_requests?
        assert_equal "Boto::Plugin::RackMiddlewareTest::Spy", rack.middleware_name
      end

      def test_new_runs_once_at_build_with_the_next_app_args_options_and_block
        log = []
        block = proc { :block }
        inner = ->(_env) { [200, {}, ["ok"]] }
        rack = RackMiddleware.new(env_name: "test", middleware: Spy, args: [1, 2],
                                  options: { log: log, mode: :fast }, block: block)

        app = Stack.build([rack], inner)
        app.call({ trail: [] })
        app.call({ trail: [] })

        assert_equal 1, log.size
        assert_same inner, log.first[:app]
        assert_equal [1, 2], log.first[:args]
        assert_equal({ mode: :fast }, log.first[:options])
        assert_same block, log.first[:block]
      end

      def test_args_and_options_are_frozen
        rack = build_rack(Spy, args: [1], options: { log: [], mode: :fast })

        assert_predicate rack.args, :frozen?
        assert_predicate rack.options, :frozen?
      end

      def test_middleware_runs_between_two_plugins
        env = { trail: [] }
        inner = lambda do |inner_env|
          inner_env[:trail] << :inner
          [200, {}, ["ok"]]
        end
        rack = build_rack(Spy, options: { log: [] })
        app = Stack.build([recorder(:before), rack, recorder(:after)], inner)

        app.call(env)

        assert_equal %i[before spy after inner], env[:trail]
      end

      def test_middleware_that_answers_without_calling_the_app_stops_the_chain
        env = { trail: [] }
        inner = ->(_env) { flunk "inner app must not run" }
        app = Stack.build([recorder(:before), build_rack(Halting)], inner)

        status, _headers, body = app.call(env)

        assert_equal 418, status
        assert_equal ["halted"], body
        assert_equal [:before], env[:trail]
      end

      def test_error_raised_in_the_middleware_is_answered_by_on_error
        app = Stack.build([build_rack(Raising)], ->(_env) { flunk }, on_error: ON_ERROR)

        assert_equal [500, {}, ["boom"]], app.call({})
      end

      def test_error_raised_in_the_middleware_goes_up_without_on_error
        app = Stack.build([build_rack(Raising)], ->(_env) { flunk })

        assert_raises(RuntimeError) { app.call({}) }
      end

      def test_constructor_that_rejects_the_app_fails_the_boot_with_name_and_location
        rack = build_rack(NoArguments, location: "config/plugins.rb:4")

        error = assert_raises(ArgumentError) { Stack.build([rack], ->(_env) { flunk }) }

        assert_match(%r{\Aplugin\.rack Boto::Plugin::RackMiddlewareTest::NoArguments \(config/plugins\.rb:4\): },
                     error.message)
        assert_match(/wrong number of arguments/, error.message)
      end

      def test_object_without_call_fails_the_boot_with_name_and_location
        rack = build_rack(Inert, location: "config/plugins.rb:7")

        error = assert_raises(ArgumentError) { Stack.build([rack], ->(_env) { flunk }) }

        assert_equal "plugin.rack Boto::Plugin::RackMiddlewareTest::Inert (config/plugins.rb:7): " \
                     "Boto::Plugin::RackMiddlewareTest::Inert instance does not respond to #call",
                     error.message
      end

      private

      def recorder(label)
        Recorder.new(env_name: "test", label: label)
      end

      def build_rack(middleware, **)
        RackMiddleware.new(env_name: "test", middleware: middleware, **)
      end
    end
  end
end
