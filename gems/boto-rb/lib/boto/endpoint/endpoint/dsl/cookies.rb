# frozen_string_literal: true

module Boto
  class Endpoint
    module Dsl
      # Cookie declarations of an endpoint: cookie reads one, sets_cookie writes one with fixed options.
      # Checked at boot, so a wrong option stops the boot instead of answering a request.
      module Cookies
        NO_READ_COOKIES = [].freeze
        NO_WRITTEN_COOKIES = {}.freeze
        NAMES_MESSAGE = "cookie needs at least one name"
        DUPLICATE_MESSAGE = "cookie %<name>s already declared"
        UNKNOWN_OPTION_MESSAGE = "unknown cookie option: %<keys>s"
        SAME_SITE_MESSAGE = "same_site must be :strict, :lax or :none, not %<value>s"
        SECURE_REQUIRED_MESSAGE = "same_site: :none needs secure: true"
        SAME_SITE_NONE = :none

        def cookie(*names)
          raise ArgumentError, NAMES_MESSAGE if names.empty?

          names.each { |name| declare_read(Endpoint::Cookies.name_for(name)) }
          @cookies_declared = true
        end

        def sets_cookie(name, **options)
          name = Endpoint::Cookies.name_for(name)
          raise ArgumentError, format(DUPLICATE_MESSAGE, name: name) if written_cookies.key?(name)

          ensure_known_options!(options)
          ensure_same_site!(options)
          @written_cookies = written_cookies.merge(name => options.freeze).freeze
          @cookies_declared = true
        end

        def read_cookies = @read_cookies || NO_READ_COOKIES

        def written_cookies = @written_cookies || NO_WRITTEN_COOKIES

        # The runner reads this once per request, so it is a plain ivar test, not a computation.
        def cookies? = @cookies_declared == true

        private

        def declare_read(name)
          raise ArgumentError, format(DUPLICATE_MESSAGE, name: name) if read_cookies.include?(name)

          @read_cookies = (read_cookies + [name]).freeze
        end

        def ensure_known_options!(options)
          unknown = options.keys - Endpoint::Cookies::DECLARABLE
          raise ArgumentError, format(UNKNOWN_OPTION_MESSAGE, keys: unknown.join(", ")) unless unknown.empty?
        end

        def ensure_same_site!(options)
          same_site = options[:same_site]
          return if same_site.nil?

          unless Endpoint::Cookies::SAME_SITE.include?(same_site)
            raise ArgumentError, format(SAME_SITE_MESSAGE, value: same_site.inspect)
          end
          raise ArgumentError, SECURE_REQUIRED_MESSAGE if same_site == SAME_SITE_NONE && options[:secure] != true
        end
      end
    end
  end
end
