# frozen_string_literal: true

module Boto
  module CLI
    module Gemfiles
      # Names the gem that defines a plugin class, or nil when the class does not come from a gem.
      class PluginGems
        # Only require paths count: a class defined in a gem's test folder does not belong to the gem.
        def self.gem_name(klass, specs: Gem.loaded_specs.values)
          return if klass.name.nil?

          path = Object.const_source_location(klass.name)&.first
          return unless path

          specs.find { |spec| spec.full_require_paths.any? { path.start_with?("#{_1}/") } }&.name
        end
      end
    end
  end
end
