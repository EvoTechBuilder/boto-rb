# frozen_string_literal: true

require "rack"

module Boto
  module Web
    # The browser of one request, as a view or a component reads it (proposal 0058): where the page is, the language
    # and the time zone. A page's GET reads the request; an envelope carries what the runtime knows. Only an action
    # keeps commands (navigate, copy...): its answer carries them, and the browser runs them after the states.
    class Browser
      NO_COMMANDS = "browser commands run in an action: a page's mount and a refresh only read the browser"
      # Shared and frozen: a request without a browser answer, or an envelope without the browser's info, allocates none.
      NO_INFO = {}.freeze
      NO_QUEUED = [].freeze
      SAME_SITE = %r{\A/(?![/\\])[^[:cntrl:]]*\z}
      SITE_PATH_MESSAGE = "navigate and replace take a path of this site (starts with / and not //): %s"

      class << self
        def for_page(env)
          request = Rack::Request.new(env)
          new(location: { path: request.path, query: Untrusted.query(env["QUERY_STRING"]) },
              language: accept_language(env), time_zone: nil, commands: false)
        end

        def for_envelope(envelope, env)
          info = envelope["browser"]
          info = NO_INFO unless info.is_a?(Hash)
          new(location: location_of(info["location"]), language: Untrusted.text(info["language"]) || accept_language(env),
              time_zone: Untrusted.text(info["time_zone"]), commands: envelope["kind"] == "action")
        end

        private

        # The path and query the runtime sent; a location that is not a path of the page is no location.
        def location_of(raw)
          path, query = Untrusted.text(raw, max: Untrusted::MAX_LOCATION)&.split("?", 2)
          return nil unless path&.start_with?("/")

          { path:, query: Untrusted.query(query) }
        end

        def accept_language(env) = env["HTTP_ACCEPT_LANGUAGE"]&.split(",", 2)&.first&.split(";", 2)&.first&.strip
      end

      attr_reader :location, :language, :time_zone

      def initialize(location:, language:, time_zone:, commands:)
        @location = location
        @language = language
        @time_zone = time_zone
        @commands_allowed = commands
        @commands = nil
      end

      # The commands the action queued, in order; the list is made by the first one.
      def commands = @commands || NO_QUEUED

      def navigate(path) = queue("navigate", site_path(path))

      def replace(path) = queue("replace", site_path(path))

      def back = queue("back")

      def copy(text) = queue("copy", string(text))

      def focus(selector) = queue("focus", string(selector))

      def scroll_to(selector) = queue("scroll_to", string(selector))

      # A browser with no request (a component built in a test, or outside the app): nothing to read.
      NONE = new(location: nil, language: nil, time_zone: nil, commands: false).freeze

      private

      def queue(name, *args)
        raise ArgumentError, NO_COMMANDS unless @commands_allowed

        (@commands ||= []) << [name, *args]
        nil
      end

      def site_path(path)
        raise ArgumentError, format(SITE_PATH_MESSAGE, path.inspect) unless path.is_a?(String) && SAME_SITE.match?(path)

        path
      end

      def string(value)
        raise ArgumentError, "a browser command takes a String, not #{value.class}" unless value.is_a?(String)

        value
      end
    end
  end
end
