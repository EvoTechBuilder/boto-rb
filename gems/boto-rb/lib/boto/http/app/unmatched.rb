# frozen_string_literal: true

module Boto
  class App
    # Answers the requests no route claims: an OpenAPI document in development, 405 when another verb claims the
    # path, the fallback app, or 404. Runs only after a miss, so matched requests pay nothing.
    class Unmatched
      def initialize(router:, openapi:, fallback:)
        @router = router
        @openapi = openapi
        @fallback = fallback
      end

      def call(verb, path, env)
        entry = openapi_entry(verb, path)
        return openapi_response(entry, env) if entry

        allowed = @router.allowed_verbs(path)
        return not_found(env) if allowed.empty?

        Boto::Error::MethodNotAllowed.new(allowed).to_response
      end

      private

      def openapi_entry(verb, path)
        return nil unless @openapi && (verb == GET || verb == HEAD)

        @openapi.find(path)
      end

      def openapi_response(entry, env)
        [200, { "content-type" => JSON_HEADERS_TYPE }, [entry.prefixed.json_for(env["SCRIPT_NAME"])]]
      end

      # Only a path no route claims reaches the fallback; a path with another verb is still 405.
      def not_found(env)
        return Boto::Error::NotFound.new.to_response unless @fallback

        @fallback.call(env)
      end
    end
  end
end
