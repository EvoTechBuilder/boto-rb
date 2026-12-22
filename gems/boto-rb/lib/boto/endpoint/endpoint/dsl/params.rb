# frozen_string_literal: true

module Boto
  class Endpoint
    module Dsl
      # Input declarations: the typed params and the body schema of an endpoint.
      module Params
        include Parameters

        def body(schema, form: false)
          raise ArgumentError, "body already declared" if @body_schema
          raise ArgumentError, EVENTS_CONFLICT_MESSAGE if events?
          raise ArgumentError, SOCKET_CONFLICT_MESSAGE if socket?
          raise ArgumentError, BODY_MESSAGE unless schema_class?(schema)
          raise ArgumentError, FORM_OPTION_MESSAGE unless [true, false].include?(form)
          raise ArgumentError, FORM_FILE_MESSAGE if form && schema.form_file?

          @body_schema = schema
          @form_body = form
        end

        attr_reader :body_schema

        def form_body? = @form_body == true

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
