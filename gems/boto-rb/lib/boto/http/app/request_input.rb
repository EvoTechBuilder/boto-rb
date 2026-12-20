# frozen_string_literal: true

module Boto
  class App
    # Per request: reads the query and the body of a request and turns them into the keyword args of an endpoint call.
    module RequestInput
      QUERY_MESSAGE = "invalid query string"
      QUERY_ERRORS = [
        Rack::QueryParser::QueryLimitError, Rack::QueryParser::ParamsTooDeepError, Rack::Utils::InvalidParameterError
      ].freeze

      module_function

      def plain_args(entry, path_params, env)
        query, body = entry.needs_input ? read_input(env) : NO_INPUT
        entry.endpoint.params.call(path: path_params, query: query, body: body)
      end

      # The body is read once, through the schema; params only see the query, so they never touch the body.
      def body_args(entry, path_params, env, files = nil)
        query = entry.needs_query ? query_hash(env) : EMPTY
        args = entry.endpoint.params.call(path: path_params, query: query, body: EMPTY)
        args.merge(body: files ? form_body(entry, files) : parsed_body(entry, env))
      end

      def parsed_body(entry, env)
        coerce_body(entry.body_schema, body_hash(entry, env))
      end

      def body_hash(entry, env)
        form = entry.form_body && Boto::FormBody.form_content_type?(env["CONTENT_TYPE"])
        form ? Boto::FormBody.parse(env) : Boto::RequestBody.parse(env)
      end

      def read_input(env)
        [query_hash(env), Boto::RequestBody.parse(env)]
      end

      def query_hash(env)
        Rack::Utils.parse_query(env["QUERY_STRING"].to_s)
      rescue *QUERY_ERRORS
        raise Boto::Error::BadRequest.new(QUERY_MESSAGE)
      end

      def coerce_body(schema, input)
        schema.coerce(input)
      rescue Types::Invalid => e
        raise Boto::Error::Unprocessable.new(body_errors(e.errors))
      end

      def form_body(entry, files)
        body = coerce_body(entry.body_schema, files)
        errors = file_type_errors(entry.form_files, files)
        raise Boto::Error::Unprocessable.new(errors) if errors.any?

        body
      end

      def file_type_errors(form_files, files)
        form_files.flat_map do |key, patterns, list|
          named = list ? indexed_files(key, files[key]) : [[key, files[key]]]
          named.filter_map { |name, file| file_type_error(name, patterns, file) }
        end
      end

      def indexed_files(key, files)
        Array(files).each_with_index.map { |file, index| ["#{key}[#{index}]", file] }
      end

      def file_type_error(name, patterns, file)
        return if file.nil? || FormFile::Sniffer.match?(file.content_type, patterns)

        { param: name, message: "must be one of: #{patterns.join(', ')}" }
      end

      def body_errors(errors)
        errors.map { |error| { param: error_param(error[:path]), message: error[:message] } }
      end

      def error_param(path)
        path.empty? ? BODY_PARAM : path
      end
    end
  end
end
