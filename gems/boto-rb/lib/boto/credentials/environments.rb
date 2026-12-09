# frozen_string_literal: true

module Boto
  class Credentials
    # Top-level keys named after an environment are blocks: the current one is merged over the common keys,
    # the other blocks are dropped.
    module Environments
      DEFAULT_NAMES = %w[development test production].freeze
      BLOCK_MESSAGE = "credentials: %<name>s must be a YAML mapping"

      def self.merge(hash, env_name:, names:)
        current = env_name.to_s
        blocks = names.map(&:to_s) | [current]
        common = hash.reject { |key, _| blocks.include?(key.to_s) }
        deep_merge(common, current_block(hash, current))
      end

      def self.current_block(hash, current)
        block = hash.find { |key, _| key.to_s == current }&.last
        return {} if block.nil?
        raise InvalidContent, format(BLOCK_MESSAGE, name: current) unless block.is_a?(Hash)

        block
      end

      def self.deep_merge(base, override)
        base.merge(override) { |_key, old, new| old.is_a?(Hash) && new.is_a?(Hash) ? deep_merge(old, new) : new }
      end

      private_class_method :current_block, :deep_merge
    end
  end
end
