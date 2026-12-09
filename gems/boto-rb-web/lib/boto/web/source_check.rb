# frozen_string_literal: true

module Boto
  module Web
    # Boot only: refuses a component's source that the render could not run (proposal 0058, "O que o source aceita").
    # The endpoint must be one of this app, read only (get or query), with returns and no events, and its required
    # params must come from the component's inputs or fixed values.
    class SourceCheck
      READ_VERBS = %w[GET QUERY].freeze
      NOT_REGISTERED = "%<component>s: source %<endpoint>s is not an endpoint of this app"
      VERB = "%<component>s: source %<endpoint>s is %<verb>s: a source reads, so it needs get or query"
      EVENTS = "%<component>s: source %<endpoint>s declares events, so it cannot be a source"
      RETURNS = "%<component>s: source %<endpoint>s needs returns"
      MISSING_PARAM = "%<component>s: source %<endpoint>s needs the param %<param>s: map it to an input or a value"
      UNKNOWN_PARAM = "%<component>s: source %<endpoint>s has no param %<param>s"
      UNKNOWN_INPUT = "%<component>s: source maps %<param>s to the input %<input>s, which %<component>s does not declare"

      def initialize(builder)
        @builder = builder
      end

      def call(component)
        source = component.definition.source
        return unless source

        entry = @builder.endpoint_entry(source.endpoint)
        refuse!(NOT_REGISTERED, component, source) unless entry
        check_reads!(component, source, entry)
        check_params!(component, source)
      end

      private

      def check_reads!(component, source, entry)
        verb = source.endpoint.route.first
        refuse!(VERB, component, source, verb:) unless READ_VERBS.include?(verb)
        refuse!(EVENTS, component, source) if entry.events
        refuse!(RETURNS, component, source) unless entry.return_schema
      end

      def check_params!(component, source)
        declared = source.endpoint.params.names
        source.endpoint.params.definitions.each do |definition|
          next unless definition.required && !source.mapping.key?(definition.name)

          refuse!(MISSING_PARAM, component, source, param: definition.name)
        end
        source.mapping.each { |param, from| check_mapping!(component, source, declared, param, from) }
      end

      def check_mapping!(component, source, declared, param, from)
        refuse!(UNKNOWN_PARAM, component, source, param:) unless declared.include?(param)
        return unless from.is_a?(Symbol) && !component.definition.input_names.include?(from)

        refuse!(UNKNOWN_INPUT, component, source, param:, input: from)
      end

      def refuse!(message, component, source, **values)
        raise RegistryError, format(message, component: component.name, endpoint: source.endpoint.name, **values)
      end
    end
  end
end
