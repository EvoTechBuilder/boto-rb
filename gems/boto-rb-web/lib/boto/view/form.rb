# frozen_string_literal: true

module Boto
  class View
    # A form of a view, built from the body of an endpoint (see View.form): its scalar fields of the first level, each
    # one a state of the view. A field named like a secret is refused, because the snapshot carries the states.
    class Form
      WRITE_VERBS = %w[POST PUT PATCH DELETE].freeze
      # Same rule as Boto::CLI::Warnings::SecretState::SECRET_NAME, which the CLI checks; the web does not load the CLI.
      SECRET_NAME = /password|secret|token|api_key|apikey|credential/
      NO_BODY_MESSAGE = "form %<name>s: %<endpoint>s has no body"
      VERB_MESSAGE = "form %<name>s: %<endpoint>s answers %<verb>s; a form needs POST, PUT, PATCH or DELETE"
      SECRET_MESSAGE = "form %<name>s: the field %<field>s would be kept in the snapshot, which is signed but not " \
                       "encrypted; keep it out of the form"

      attr_reader :name, :endpoint, :fields

      def initialize(name:, endpoint:)
        @name = name
        @endpoint = endpoint
        check_endpoint!
        @fields = scalar_fields.each { refuse_secret!(_1) }.freeze
        freeze
      end

      def field_error_state(field) = :"#{field.name}_error"

      def errors_state = :"#{name}_errors"

      private

      def check_endpoint!
        raise ArgumentError, format(NO_BODY_MESSAGE, name:, endpoint: endpoint.name) unless endpoint.body_schema

        verb = endpoint.route&.first
        return if WRITE_VERBS.include?(verb)

        raise ArgumentError, format(VERB_MESSAGE, name:, endpoint: endpoint.name, verb:)
      end

      def scalar_fields
        endpoint.body_schema.fields.reject { |field| nested?(field.declared_type) }
      end

      def nested?(declared_type) = declared_type.is_a?(Array) || Boto::Types::SchemaRef.schema?(declared_type)

      def refuse_secret!(field)
        return unless SECRET_NAME.match?(field.name.to_s)

        raise ArgumentError, format(SECRET_MESSAGE, name:, field: field.name)
      end
    end
  end
end
