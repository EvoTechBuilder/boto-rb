# frozen_string_literal: true

module Boto
  class App
    # Runs a matched endpoint: its route and deprecation headers, its input, its guard, the call and the response.
    # Subscriptions the call opened and did not hand to a stream are closed here, also when the call raises.
    class EndpointRunner
      NO_SUBSCRIPTIONS = [].freeze
      CONTENT_TYPE_HEADER = "content-type"
      CONTENT_LENGTH_HEADER = "content-length"

      def initialize(upload_max_size:, file_types:, stream_response:, socket_response:, env_name:)
        @upload_max_size = upload_max_size
        @file_types = file_types
        @stream_response = stream_response
        @socket_response = socket_response
        @cookie_policy = Boto::Endpoint::Cookies::Policy.new(env_name: env_name).freeze
      end

      def respond(match, env)
        entry = match.target
        return view_respond(entry, match, env) if html_view?(entry, env)
        return run_matched(entry, match, env) unless entry.deprecation

        deprecated_response(entry, match, env)
      end

      # Also the runner that the plugin and middleware stacks of an entry wrap.
      def call(entry, path_params, env)
        return run_multipart(entry, path_params, env) if entry.form_files

        args = if entry.body_schema
                 RequestInput.body_args(entry, path_params, env)
               else
                 RequestInput.plain_args(entry, path_params, env)
               end
        entry.guard&.check!(env, args)
        invoke(entry, args, env)
      end

      private

      def run_matched(entry, match, env)
        env[ROUTE_KEY] = entry.route
        return call(entry, match.params, env) unless entry.handler

        env[PATH_PARAMS_KEY] = match.params
        entry.handler.call(env)
      end

      # Errors raised by the endpoint or its plugins are answered here too, so they carry the headers as well.
      def deprecated_response(entry, match, env)
        with_headers(run_matched(entry, match, env), entry.deprecation)
      rescue Boto::Error => e
        with_headers(e.to_response, entry.deprecation)
      end

      def with_headers(response, headers)
        [response[0], response[1].merge(headers), response[2]]
      end

      # The tempfiles outlive the endpoint call, so they are removed even when it raises.
      def run_multipart(entry, path_params, env)
        files, tempfiles = MultipartBody.parse(env, max_size: @upload_max_size, extra_types: @file_types.extra_types)
        args = RequestInput.body_args(entry, path_params, env, files)
        entry.guard&.check!(env, args)
        invoke(entry, args, env)
      ensure
        MultipartBody.cleanup(tempfiles) if tempfiles
      end

      def invoke(entry, args, env)
        cookies = entry.endpoint.cookies?
        env[Boto::Endpoint::Cookies::POLICY_KEY] = @cookie_policy if cookies
        result = entry.endpoint.new(env).call(**args)
        response = success_response(entry, result, env)
        cookies ? with_cookies(env, response) : response
      rescue Boto::Error => e
        # A failed call still answers its cookies, e.g. a delete_cookie before unauthorized.
        raise unless cookies && Boto::Endpoint::Cookies.queued?(env)

        with_cookies(env, e.to_response)
      ensure
        close_unadopted(env, result)
      end

      def success_response(entry, result, env)
        return @stream_response.call(entry, result, env) if entry.events
        return @socket_response.call(entry, result, env) if entry.socket
        return ResponseBuilder.redirect_response(result, env) if result.is_a?(Boto::Endpoint::Redirect)
        return view_response(entry, result, env) if html_view?(entry, env)

        ResponseBuilder.success_response(entry, result)
      end

      # Views live outside versioned folders, so a view entry never has deprecation headers. The plugin and endpoint
      # layers answer their errors as problem+json triples; on an HTML request those become the view's error page,
      # keeping the headers (Set-Cookie, WWW-Authenticate, Retry-After).
      # The view reads the params the endpoint ran with from the path params (PageResponder), with or without a handler.
      def view_respond(entry, match, env)
        env[PATH_PARAMS_KEY] = match.params
        response = begin
          run_matched(entry, match, env)
        rescue Boto::Error => e
          e.to_response
        end
        return response unless response[1][CONTENT_TYPE_HEADER] == Boto::Problem::CONTENT_TYPE

        error_page(entry, response, env)
      end

      def error_page(entry, (status, headers, body), env)
        body.close if body.respond_to?(:close)
        page_status, page_headers, page_body = entry.view.error(status, env)
        # The triple already carries the queued cookies: invoke applies them to an error it answers.
        [page_status, headers.except(CONTENT_TYPE_HEADER, CONTENT_LENGTH_HEADER).merge(page_headers), page_body]
      end

      def html_view?(entry, env)
        entry.view && HtmlPreference.html?(env[HtmlPreference::ACCEPT_KEY])
      end

      def view_response(entry, result, env)
        return ResponseBuilder.success_response(entry, result) if result.is_a?(RackResponse)

        entry.view.call(view_value(entry, result), env)
      end

      # The value a JSON answer would carry; an Operation failure is raised, so the view gets it as its error.
      def view_value(entry, result)
        value = result.is_a?(Boto::Operation::Result) ? operation_value(result) : result
        value.nil? ? nil : ResponseBuilder.serialize_value(entry, value)
      end

      def operation_value(result)
        raise InProcessCall::Failure.of(result.failure) unless result.success?

        result.value
      end

      # Copies the headers: a response may share its hash, and only cookie endpoints pay for the copy.
      def with_cookies(env, response)
        [response[0], Boto::Endpoint::Cookies.apply(env, response[1].dup), response[2]]
      end

      def close_unadopted(env, result)
        open = env[Boto::PubSub::Helpers::SUBSCRIPTIONS_KEY]
        return unless open

        adopted = result.is_a?(Stream::Pending) ? result.subscriptions : NO_SUBSCRIPTIONS
        open.each { |subscription| subscription.close unless adopted.include?(subscription) }
      end
    end
  end
end
