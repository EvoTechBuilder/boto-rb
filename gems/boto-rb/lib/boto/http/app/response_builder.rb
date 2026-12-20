# frozen_string_literal: true

module Boto
  class App
    # Per request: turns what an endpoint returned (a value, nil, an Operation result or a failure) into a Rack triple.
    module ResponseBuilder
      LOCATION_HEADER = "location"
      SCRIPT_NAME_KEY = "SCRIPT_NAME"
      REQUEST_METHOD_KEY = "REQUEST_METHOD"
      UNSAFE_METHODS = %w[POST PUT PATCH DELETE].freeze

      module_function

      def success_response(entry, result)
        return operation_response(entry, result) if result.is_a?(Boto::Operation::Result)
        return result.to_a if result.is_a?(RackResponse)
        return [NO_CONTENT, {}, []] if result.nil?

        [entry.status, { "content-type" => JSON_HEADERS_TYPE }, [JSON.generate(serialize_value(entry, result))]]
      end

      # The Location carries the SCRIPT_NAME the request came in under: a gateway mounts the project under /<name>.
      # An external location is sent as it is, since it does not live under the project.
      def redirect_response(redirect, env)
        return ExitPage.response(redirect.location) if exit_page?(redirect, env)

        [redirect.status, { LOCATION_HEADER => redirect_location(redirect, env) }, []]
      end

      # A redirect of a form submit to another origin is blocked by form-action 'self', so an HTML request gets a page.
      def exit_page?(redirect, env)
        redirect.external && UNSAFE_METHODS.include?(env[REQUEST_METHOD_KEY]) &&
          HtmlPreference.html?(env[HtmlPreference::ACCEPT_KEY])
      end

      def redirect_location(redirect, env)
        return redirect.location if redirect.external

        env[SCRIPT_NAME_KEY].to_s + redirect.location
      end

      # The payload the endpoint's returns declares (a Hash or an Array); without returns, the value as it is.
      def serialize_value(entry, result)
        entry.return_schema ? serialize_result(entry, result) : result
      end

      def operation_response(entry, result)
        return failure_response(result.failure) unless result.success?

        success_response(entry, result.value)
      end

      # Details stay out of the response on purpose: they may hold internal data.
      def failure_response(failure)
        Boto::Problem.response(
          FAILURE_STATUSES.fetch(failure.code, UNPROCESSABLE),
          detail: failure.message,
          code: failure.code
        )
      end

      def serialize_result(entry, result)
        return entry.return_schema.serialize(result) unless entry.returns_list

        serialize_list(entry, result)
      end

      def serialize_list(entry, result)
        # Any collection with map (Array, ORM relation) is accepted; a Hash would iterate pairs.
        if result.is_a?(Hash) || !result.respond_to?(:map)
          raise Boto::Schema::OutputError, "#{entry.endpoint.name} must return a list"
        end

        result.map { |item| entry.return_schema.serialize(item) }
      end
    end
  end
end
