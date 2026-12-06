# frozen_string_literal: true

module Boto
  module Web
    # The route label of each action, refresh, block and mount of the views and components of one project:
    # POST /_boto/web/<class>#<name>. Built once at boot from the registry, so the labels are only ever the ones the
    # project declares, never a name the browser sent (see proposal 0053).
    class RouteLabels
      PREFIX = "#{AppExtension::ACTIONS_PATH}/"
      SEPARATOR = "#"
      # Symbols, so an action named like one of them (say, "refresh") can never take the label of the protocol kind.
      KINDS = %i[refresh block mount].freeze

      def initialize(registry:, namespace:)
        @table = (registry.views + registry.components).to_h { [_1, labels_of(_1, namespace)] }.freeze
        @routes = @table.values.flat_map(&:values).freeze
        freeze
      end

      def for(klass, name) = @table.dig(klass, name)

      def each_route(&) = @routes.each(&)

      private

      def labels_of(klass, namespace)
        base = "#{PREFIX}#{class_path(klass, namespace)}#{SEPARATOR}"
        actions = klass.definition.actions.to_h { [_1.to_s.freeze, "#{base}#{_1}".freeze] }
        KINDS.each_with_object(actions) { |kind, labels| labels[kind] = "#{base}#{kind}".freeze }.freeze
      end

      # Storefront::Components::BuyButton -> "components/buy_button": the class without the project's namespace.
      def class_path(klass, namespace)
        klass.name.delete_prefix("#{namespace.name}::").split("::").map { Boto::Model::Naming.underscore(_1) }.join("/")
      end

      # The labels of a project without views or components: the dispatcher's default when nothing is declared.
      NONE = new(registry: Registry.new, namespace: Object)
    end
  end
end
