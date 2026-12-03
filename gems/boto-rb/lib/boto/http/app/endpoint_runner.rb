# frozen_string_literal: true

module Boto
  class App
    # Runs a matched endpoint: its route and deprecation headers, its input, its guard, the call and the response.
    # Subscriptions the call opened and did not hand to a stream are closed here, also when the call raises.
    class EndpointRunner
      NO_SUBSCRIPTIONS = [].freeze

      def initialize(upload_max_size:, file_types:, stream_response:)
        @upload_max_size = upload_max_size
        @file_types = file_types
        @stream_response = stream_response
      end

      def respond(match, env)
        entry = match.target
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
        result = entry.endpoint.new(env).call(**args)
        return ResponseBuilder.success_response(entry, result) unless entry.events

        @stream_response.call(entry, result, env)
      ensure
        close_unadopted(env, result)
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
