# frozen_string_literal: true

require "set"

module Boto
  # Old names of the middlewares: `Pedidos::RequestId` still resolves to `Pedidos::Middlewares::RequestId`
  # until 1.0. The loader extends it onto the project namespace, so a constant the project defines itself wins.
  module LegacyMiddlewareAliases
    WARNING = "%<legacy>s is deprecated; use %<current>s (removed in 1.0)"

    def const_missing(name)
      return super unless legacy_middleware?(name)

      warn_once(name)
      middlewares_module.const_get(name, false)
    end

    private

    def legacy_middleware?(name)
      const_defined?(ProjectLoader::MIDDLEWARES_NAMESPACE, false) && middlewares_module.const_defined?(name, false)
    end

    def middlewares_module = const_get(ProjectLoader::MIDDLEWARES_NAMESPACE, false)

    def warn_once(name)
      @warned_legacy_names ||= Set.new
      return unless @warned_legacy_names.add?(name)

      namespace = self.name
      warn format(WARNING, legacy: "#{namespace}::#{name}",
                           current: "#{namespace}::#{ProjectLoader::MIDDLEWARES_NAMESPACE}::#{name}")
    end
  end
end
