# frozen_string_literal: true

require "json"
require "rack/utils"

module Boto
  module ManagementUi
    module Monitor
      # Rack app of the monitor's JSON endpoints. The gateway mounts it under /_boto/monitor and passes PATH_INFO
      # relative to that prefix, such as "/services/pedidos/routes.json".
      class Api
        SERVICE = "[a-z][a-z0-9_]*"
        TRACE_ID = "\\h{32}"
        JSON_TYPE = "application/json"
        READ_METHODS = %w[GET HEAD].freeze
        DEFAULT_PERIOD = "1h"
        MAX_JOB_LENGTH = 200
        ROUTES = {
          %r{\A/solution\.json\z} => :solution,
          %r{\A/services\.json\z} => :services,
          %r{\A/services/(?<service>#{SERVICE})/routes\.json\z} => :routes,
          %r{\A/services/(?<service>#{SERVICE})/charts\.json\z} => :charts,
          %r{\A/services/(?<service>#{SERVICE})/errors\.json\z} => :errors,
          %r{\A/services/(?<service>#{SERVICE})/n_plus_ones\.json\z} => :n_plus_ones,
          %r{\A/services/(?<service>#{SERVICE})/traces\.json\z} => :traces,
          %r{\A/services/(?<service>#{SERVICE})/traces/(?<trace_id>#{TRACE_ID})\.json\z} => :trace,
          %r{\A/services/(?<service>#{SERVICE})/runtime\.json\z} => :runtime,
          %r{\A/services/(?<service>#{SERVICE})/pages\.json\z} => :pages,
          %r{\A/services/(?<service>#{SERVICE})/browser_errors\.json\z} => :browser_errors,
          %r{\A/services/(?<service>#{SERVICE})/browser_calls\.json\z} => :browser_calls,
          %r{\A/services/(?<service>#{SERVICE})/streams\.json\z} => :streams,
          %r{\A/services/(?<service>#{SERVICE})/jobs\.json\z} => :jobs
        }.freeze

        def initialize(queries:)
          @queries = queries
        end

        def call(env)
          return method_not_allowed(env) unless READ_METHODS.include?(env["REQUEST_METHOD"])

          name, captures = match(env["PATH_INFO"].to_s)
          return error(env, 404, "not found") unless name

          query = Rack::Utils.parse_query(env["QUERY_STRING"].to_s)
          problem = query_problem(query)
          return error(env, 400, problem) if problem

          data = @queries.public_send(name, **arguments(name, captures, query))
          data.nil? ? error(env, 404, "not found") : reply(env, 200, data)
        end

        private

        def method_not_allowed(env)
          reply(env, 405, { "error" => "method not allowed" }, "allow" => READ_METHODS.join(", "))
        end

        def error(env, status, message)
          reply(env, status, { "error" => message })
        end

        def match(path)
          ROUTES.each do |pattern, name|
            found = pattern.match(path)
            return [name, found.named_captures.to_h { |key, value| [key.to_sym, Text.utf8(value)] }] if found
          end
          nil
        end

        # A repeated parameter parses to an Array, which job_name? refuses like any other bad value.
        def query_problem(query)
          return "period must be one of #{Period::SECONDS.keys.join(', ')}" unless Period.valid?(period_of(query))
          return "job must be text of at most #{MAX_JOB_LENGTH} characters" unless job_name?(query["job"])

          nil
        end

        def period_of(query) = query.fetch("period", DEFAULT_PERIOD)

        def job_name?(value) = value.nil? || (value.is_a?(String) && value.length <= MAX_JOB_LENGTH)

        # Passes only the keywords the query method takes: `period` and `job` reach only the ones that declare them.
        def arguments(name, captures, query)
          keywords = @queries.method(name).parameters.map(&:last)
          captures.merge(period: period_of(query), job: query["job"]).slice(*keywords)
        end

        def reply(env, status, body, headers = {})
          text = JSON.generate(body)
          head = { "content-type" => JSON_TYPE, "cache-control" => "no-store", "content-length" => text.bytesize.to_s }
          [status, head.merge(headers), env["REQUEST_METHOD"] == "HEAD" ? [] : [text]]
        end
      end
    end
  end
end
