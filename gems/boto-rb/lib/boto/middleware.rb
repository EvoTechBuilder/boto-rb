# frozen_string_literal: true

require "rack/request"

module Boto
  # Base class of project middleware: a plain Rack middleware, outside the plugin format.
  # It wraps any app that responds to call(env) and returns the Rack triple [status, headers, body].
  class Middleware
    include ProjectApp

    attr_reader :app

    # declarations is a list of [klass, options]; the first one is the outermost and sees the request first.
    # With on_error, call_next answers the errors of the next middleware (see Boto::ErrorBoundary). The inner app
    # is left as is: the App's dispatch and endpoint run already answer their own errors.
    def self.chain(declarations, inner, on_error: nil)
      declarations.reverse.reduce(inner) do |app, (klass, options)|
        klass.new(app.equal?(inner) ? app : ErrorBoundary.wrap(app, on_error), **options)
      end
    end

    def initialize(app, **options)
      @app = app
      configure(**options)
    end

    def call(env) = call_next(env)

    private

    def call_next(env) = app.call(env)

    # Not memoized: one instance serves every concurrent request.
    def request(env) = Rack::Request.new(env)

    def configure = nil

    def concurrently(*callables, timeout: nil) = Concurrency.run(callables, timeout: timeout)
  end
end
