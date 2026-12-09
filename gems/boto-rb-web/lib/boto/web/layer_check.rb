# frozen_string_literal: true

module Boto
  module Web
    # Boot check (development and test only): a view or a component reads through its endpoint, so it must not reach
    # the operations, repositories or models of its project or its refs. Production does not run it.
    class LayerCheck
      CHECKED_ENVIRONMENTS = %w[development test].freeze
      MESSAGE = "%<file>s:%<line>s uses %<constant>s; read it through the endpoint (call_endpoint or source)"
      SEPARATOR = "\n"

      def self.checked?(env_name) = CHECKED_ENVIRONMENTS.include?(env_name)

      # owners: the Boto::ViewLayer::Owner of the project first, then of its refs.
      def initialize(owners)
        @owners = owners
      end

      def call
        return if @owners.empty?

        violations = project_layer.violations(forbidden_constants)
        raise Boto::View::LayerError, violations.map { message(_1) }.join(SEPARATOR) unless violations.empty?
      end

      private

      def project_layer = @owners.first.layer

      def forbidden_constants
        @owners.flat_map { _1.layer.layer_constants(_1.namespace) }
      end

      def message(violation)
        format(MESSAGE, file: violation.path, line: violation.line, constant: violation.constant)
      end
    end
  end
end
