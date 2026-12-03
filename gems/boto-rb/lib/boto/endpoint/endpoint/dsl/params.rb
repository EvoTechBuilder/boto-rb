# frozen_string_literal: true

module Boto
  class Endpoint
    module Dsl
      # Input declarations: the typed params and the body schema of an endpoint.
      module Params
        def param(name, type, **options)
          params.declare(name, type, **options)
        end

        def params
          @params ||= Boto::Params.new
        end

        def body(schema)
          raise ArgumentError, "body already declared" if @body_schema
          raise ArgumentError, EVENTS_CONFLICT_MESSAGE if events?
          raise ArgumentError, BODY_MESSAGE unless schema_class?(schema)

          @body_schema = schema
        end

        attr_reader :body_schema

        private

        def schema_class?(value)
          value.is_a?(Class) && value < Boto::Schema
        end

        def ensure_no_body_conflict!
          return unless body_schema && params.names.include?(:body)

          raise ArgumentError, "param :body conflicts with the body schema"
        end
      end
    end
  end
end
