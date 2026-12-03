# frozen_string_literal: true

module Boto
  # Wraps an app so an error raised inside it comes back as the response on_error builds. Plugins and
  # middlewares hand their next app through it, so whoever calls next always gets a Rack triple back.
  module ErrorBoundary
    ERROR_KEY = "boto.error"

    def self.wrap(app, on_error)
      return app unless on_error

      lambda do |env|
        app.call(env)
      rescue StandardError, NotImplementedError => e
        on_error.call(remember(env, e))
      end
    end

    # Keeps the unexpected error in env so telemetry sees what became a 500. Boto::Error is an answer, not a failure.
    def self.remember(env, error)
      env[ERROR_KEY] = error unless error.is_a?(Boto::Error)
      error
    end
  end
end
