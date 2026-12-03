# frozen_string_literal: true

module Boto
  class Endpoint
    module Dsl
      # Plugin exceptions and the auth declarations of an endpoint: skip, authenticate and authorize.
      module Security
        def skip(*names)
          raise ArgumentError, "skip needs at least one plugin name" if names.empty?

          @skipped_plugins = (skipped_plugins + names.map { |name| plugin_name(name) }).uniq.freeze
        end

        def skipped_plugins
          @skipped_plugins || NO_SKIPS
        end

        def authenticate(strategy, **options)
          raise ArgumentError, "authenticate already declared" if @authentication

          @authentication = [plugin_name(strategy), options.freeze].freeze
        end

        attr_reader :authentication

        # The block receives the principal first, then the keywords it declares (see authorize_keys).
        def authorize(&block)
          raise ArgumentError, AUTHORIZE_BLOCK_MESSAGE unless block
          raise ArgumentError, AUTHORIZE_DUPLICATE_MESSAGE if @authorization

          @authorization = block
        end

        attr_reader :authorization, :authorization_keys

        private

        def plugin_name(name)
          valid = (name.is_a?(String) || name.is_a?(Symbol)) && PLUGIN_NAME.match?(name.to_s)
          raise ArgumentError, "invalid plugin name #{name.inspect}" unless valid

          name.to_sym
        end

        def ensure_no_auth_skip_conflict!
          return unless authentication && skipped_plugins.include?(:auth)

          raise ArgumentError, "skip :auth conflicts with authenticate"
        end

        def ensure_no_authorize_skip_conflict!
          return unless @authorization && skipped_plugins.include?(:auth)

          raise ArgumentError, AUTHORIZE_SKIP_MESSAGE
        end

        def compile_authorization_keys
          return unless @authorization

          @authorization_keys = keyword_names(@authorization)
          ensure_known_authorization_keys!
        end

        # A typo in the block would otherwise answer 500 on every request.
        def ensure_known_authorization_keys!
          return if @authorization_keys == ALL_KEYWORDS

          known = params.names + (body_schema ? [:body] : [])
          unknown = @authorization_keys - known
          raise ArgumentError, format(AUTHORIZE_UNKNOWN_MESSAGE, keys: unknown.join(", ")) unless unknown.empty?
        end

        def keyword_names(block)
          return ALL_KEYWORDS if block.parameters.any? { |type, _name| type == :keyrest }

          block.parameters.filter_map { |type, name| name if KEYWORD_TYPES.include?(type) }.freeze
        end
      end
    end
  end
end
