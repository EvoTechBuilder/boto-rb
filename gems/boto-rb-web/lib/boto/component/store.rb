# frozen_string_literal: true

module Boto
  class Component
    # Where a state's value is kept between requests (proposal 0058): :local and :session in the browser's storage,
    # :cookie in a cookie the server reads and writes. The DSL checks the option at boot.
    module Store
      KINDS = %i[local session cookie].freeze
      BROWSER_KINDS = %i[local session cookie].freeze
      COOKIE_TYPES = [String, Integer, Float, Boto::Boolean].freeze
      COOKIE_PREFIX = "boto"
      # The browser writes the cookie too (proposal 0058), so both sides use the same attributes: readable by script,
      # kept a year. Secure and SameSite come from the request (PageCookies).
      COOKIE_MAX_AGE = 365 * 24 * 60 * 60
      COOKIE_OPTIONS = { http_only: false, max_age: COOKIE_MAX_AGE }.freeze
      KIND_MESSAGE = "%<name>s: store must be one of %<kinds>s, not %<kind>s"
      COOKIE_TYPE_MESSAGE = "%<name>s: a :cookie store takes String, Integer, Float or Boolean, not %<type>s"
      # RFC 6265 token: the characters a cookie name may have.
      COOKIE_NAME_PATTERN = /\A[!#$%&'*+\-.^_`|~0-9A-Za-z]+\z/
      COOKIE_NAME_MESSAGE = "%<name>s: cookie: %<cookie>s is not a valid cookie name"
      COOKIE_WITHOUT_STORE_MESSAGE = "%<name>s: cookie: needs store: :cookie"

      module_function

      def check!(name, kind, declared_type)
        return if kind.nil?
        raise ArgumentError, format(KIND_MESSAGE, name:, kinds: KINDS.join(", "), kind:) unless KINDS.include?(kind)
        return if kind != :cookie || COOKIE_TYPES.include?(declared_type)

        raise ArgumentError, format(COOKIE_TYPE_MESSAGE, name:, type: declared_type.inspect)
      end

      def check_cookie!(name, kind, cookie)
        return if cookie.nil?
        raise ArgumentError, format(COOKIE_WITHOUT_STORE_MESSAGE, name:) unless kind == :cookie
        return if COOKIE_NAME_PATTERN.match?(cookie.to_s)

        raise ArgumentError, format(COOKIE_NAME_MESSAGE, name:, cookie:)
      end

      # boto_<class in snake case>_<state>: the same name on every request of the class.
      def cookie_name(class_name, state_name)
        snake = class_name.to_s.gsub("::", "_").gsub(/([a-z\d])([A-Z])/, '\1_\2').downcase
        "#{COOKIE_PREFIX}_#{snake}_#{state_name}"
      end

      # The name the state's cookie is read and written under: the one given with cookie:, or the derived one.
      def cookie_name_for(class_name, state_name, cookie)
        cookie ? cookie.to_s : cookie_name(class_name, state_name)
      end

      # The key of a state in the browser's storage, the same one the runtime reads and writes.
      def storage_key(class_name, state_name) = "boto:#{class_name}:#{state_name}"

      # The key the runtime writes a state under: the storage key, or the cookie's name for a cookie state.
      def browser_key(class_name, state)
        state.store == :cookie ? state.cookie_name : storage_key(class_name, state.name)
      end

      # The value a cookie holds, converted by the state's type; one that does not convert gives the default.
      def from_cookie(state, raw)
        state.coerce(raw)
      rescue Boto::Types::Invalid
        state.default_value
      end
    end
  end
end
