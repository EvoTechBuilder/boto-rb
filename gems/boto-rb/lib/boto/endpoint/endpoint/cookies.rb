# frozen_string_literal: true

require "rack/utils"

module Boto
  class Endpoint
    # Cookies of an endpoint: the instance methods get_cookie, set_cookie and delete_cookie, the defaults, and the
    # Set-Cookie headers the runner puts on the response. Writes are queued in the request env until then.
    module Cookies
      KEY = "boto.endpoint.cookies"
      SCRIPT_NAME_KEY = "SCRIPT_NAME"
      POLICY_KEY = "boto.endpoint.cookies.policy"
      # The :sessions plugin stores its cookie name here on every request (the security gem may not be loaded).
      SESSION_COOKIE_ENV = "boto.session.cookie"
      SET = :set
      DELETE = :delete
      DEFAULTS = { http_only: true, same_site: :lax, path: "/" }.freeze
      SAME_SITE = %i[strict lax none].freeze
      DECLARABLE = %i[path domain same_site http_only secure].freeze
      NO_OPTIONS = {}.freeze
      NAME_MESSAGE = "cookie name must be a Symbol or a String"
      SESSION_MESSAGE = "%<name>s is the session cookie"
      UNDECLARED_MESSAGE = "%<name>s is not declared in %<klass>s: add `%<declaration>s :%<name>s` to the class"
      DEVELOPMENT = "development"
      STRICT_ENVS = %w[development test].freeze
      DEFAULT_ENV_NAME = "test"

      # strict?: undeclared cookies raise. secure?: cookies are Secure outside development.
      Policy = Data.define(:env_name) do
        def strict? = STRICT_ENVS.include?(env_name)
        def secure? = env_name != DEVELOPMENT
      end
      DEFAULT_POLICY = Policy.new(env_name: DEFAULT_ENV_NAME).freeze

      def self.name_for(name)
        raise ArgumentError, NAME_MESSAGE unless name.is_a?(Symbol) || name.is_a?(String)

        name.to_s.dup.freeze
      end

      def self.queued?(env) = env.key?(KEY)

      def self.apply(env, headers)
        prefix = env[SCRIPT_NAME_KEY]
        env[KEY]&.each { |action, name, options| write(headers, action, name, under_prefix(options, prefix)) }
        headers
      end

      # A gateway mounts the project under /<name>, so a cookie path must carry that prefix to be sent back.
      def self.under_prefix(options, prefix)
        return options if prefix.nil? || prefix.empty?

        options.merge(path: prefix + options[:path])
      end

      def self.write(headers, action, name, options)
        return Rack::Utils.set_cookie_header!(headers, name, options) if action == SET

        Rack::Utils.delete_cookie_header!(headers, name, options)
      end

      private

      def get_cookie(name)
        name = Cookies.name_for(name)
        ensure_read_declared!(name) if cookie_policy.strict?
        request.cookies[name]
      end

      def set_cookie(name, value, expires: nil, max_age: nil)
        name = Cookies.name_for(name)
        options = write_options(name, { expires: expires, max_age: max_age }.compact)
        queue_cookie(SET, name, options.merge(value: value.to_s))
      end

      def delete_cookie(name)
        name = Cookies.name_for(name)
        queue_cookie(DELETE, name, write_options(name, NO_OPTIONS))
      end

      def cookie_policy
        env[POLICY_KEY] || DEFAULT_POLICY
      end

      def ensure_read_declared!(name)
        return if self.class.read_cookies.include?(name)

        raise ArgumentError, undeclared_message(name, "cookie")
      end

      def write_options(name, call_options)
        DEFAULTS.merge({ secure: secure_default? }, declared_write(name), call_options)
      end

      def secure_default?
        cookie_policy.secure? || request.ssl?
      end

      def declared_write(name)
        declared = self.class.written_cookies[name]
        return declared if declared
        raise ArgumentError, undeclared_message(name, "sets_cookie") if cookie_policy.strict?

        NO_OPTIONS
      end

      def queue_cookie(action, name, options)
        raise ArgumentError, format(SESSION_MESSAGE, name: name) if name == env[SESSION_COOKIE_ENV]

        (env[KEY] ||= []) << [action, name, options]
      end

      def undeclared_message(name, declaration)
        format(UNDECLARED_MESSAGE, name: name, klass: self.class, declaration: declaration)
      end
    end
  end
end
