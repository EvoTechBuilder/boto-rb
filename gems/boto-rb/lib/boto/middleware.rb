# frozen_string_literal: true

require "rack/request"

module Boto
  # Base class of project middleware: a plain Rack middleware, outside the plugin format.
  # It wraps any app that responds to call(env) and returns the Rack triple [status, headers, body].
  class Middleware
    attr_reader :app

    # declarations is a list of [klass, options]; the first one is the outermost and sees the request first.
    def self.chain(declarations, inner)
      declarations.reverse.reduce(inner) { |app, (klass, options)| klass.new(app, **options) }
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
  end
end
