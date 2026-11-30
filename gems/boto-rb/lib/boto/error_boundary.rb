# frozen_string_literal: true

module Boto
  # Wraps an app so an error raised inside it comes back as the response on_error builds. Plugins and
  # middlewares hand their next app through it, so whoever calls next always gets a Rack triple back.
  module ErrorBoundary
    def self.wrap(app, on_error)
      return app unless on_error

      lambda do |env|
        app.call(env)
      rescue StandardError, NotImplementedError => e
        on_error.call(e)
      end
    end
  end
end
