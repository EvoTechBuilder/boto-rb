# frozen_string_literal: true

module Boto
  class Component
    # The `arg` declarations: each one types a keyword of the `action def` right below it.
    module Arguments
      KEYWORD_KINDS = %i[keyreq key].freeze
      REST_KIND = :keyrest

      def arg(name, type, **constraints)
        definition.add_arg(Definition::Arg.new(name:, type: Boto::Types.build(type, **constraints), declared_type: type))
      end

      # Coerces the keywords of an action from untrusted input; collects the errors of every arg.
      def coerce_args(action_name, given)
        raise ArgumentError, "#{action_name} is not an action of #{name}" unless definition.action?(action_name)

        coerced = {}
        errors = []
        definition.action_args(action_name).each_value do |arg|
          coerced[arg.name] = arg.type.coerce(given[arg.name])
        rescue Boto::Types::Invalid => e
          errors.concat(e.errors.map { |error| { path: Boto::Types.join_path(arg.name.to_s, error[:path]), message: error[:message] } })
        end
        raise Boto::Types::Invalid, errors if errors.any?

        coerced
      end

      private

      # Returns the pending args once they match the keywords of the action; raises otherwise.
      def check_action_arguments!(action_name)
        keywords = action_keyword_names(action_name)
        pending = definition.pending_args
        missing = keywords - pending.keys
        raise ArgumentError, "#{action_name} has keywords without arg: #{list(missing)}" if missing.any?

        extra = pending.keys - keywords
        raise ArgumentError, "arg without keyword in #{action_name}: #{list(extra)}" if extra.any?

        pending
      end

      # An action with no method yet has no keywords; the name check of the definition reports that case.
      def action_keyword_names(action_name)
        return [] unless method_defined?(action_name) || private_method_defined?(action_name)

        parameters = instance_method(action_name).parameters
        raise ArgumentError, "#{action_name} cannot take **rest: declare each keyword with arg" if parameters.any? { |kind, _| kind == REST_KIND }

        parameters.filter_map { |kind, keyword| keyword if KEYWORD_KINDS.include?(kind) }
      end

      def list(names) = names.map { |name| ":#{name}" }.join(", ")
    end
  end
end
