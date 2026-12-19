# frozen_string_literal: true

# Stands in for the :oidc login (not in this Gemfile): a 401 names the login page, as the session reader's does.
module Shop
  module ExpiredLogin
    class Header
      def initialize(app) = @app = app

      def call(env)
        status, headers, body = @app.call(env)
        return [status, headers, body] unless status == 401

        [status, headers.merge("X-Boto-Login" => "/login"), body]
      end
    end
  end
end

# Plugins of shop, in the order they run. The sessions key comes from BOTO_SECRET_KEY outside development.
# hosts needs ALLOWED_HOSTS outside development (a comma list); config/environments/<env>/plugins.rb changes them.
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :hosts, allow: plugin.env.fetch("ALLOWED_HOSTS", "").split(",").reject(&:empty?)
  plugin.use :secure_headers
  plugin.use :sessions
  plugin.use :csrf
  # The orders page follows a channel, and the operations publish on it.
  plugin.use :pubsub
  plugin.rack Shop::ExpiredLogin::Header
end
