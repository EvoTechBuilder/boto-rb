# frozen_string_literal: true

module Boto
  class Authentication
    class Oidc
      # The login a browser has, read from the session that oidc.sign_in wrote. Without one, a browser that asks for
      # HTML is redirected to login_path with the page as return_to; the rest of the requests get a 401 that carries
      # the login_path in X-Boto-Login, so the web runtime can navigate there.
      class SessionReader
        OIDC_PLUGIN = :oidc
        AUTH_PLUGIN = :auth
        LOGIN_STATUS = 303
        LOGIN_HEADER = "x-boto-login"
        CHALLENGE_HEADER = "www-authenticate"
        ACCEPT_KEY = "HTTP_ACCEPT"
        PATH_KEY = "PATH_INFO"
        QUERY_KEY = "QUERY_STRING"
        SCRIPT_NAME_KEY = "SCRIPT_NAME"
        ROOT_PATH = "/"
        RETURN_TO_PARAM = "return_to"
        # A path of this site: one leading "/", not "//" or "/\", no query, no control characters.
        LOCAL_PATH = %r{\A/(?![/\\])[^?#\x00-\x1f\x7f]*\z}
        BAD_PATH_MESSAGE = "login_path must be a path of this site, like \"/login/corp\", not %<value>s"
        MISSING_PLUGIN_MESSAGE = "login_path needs plugin.use :oidc, declared before :auth in config/plugins.rb"
        NO_ROUTE_MESSAGE = "login_path %<path>s must be a GET route of an endpoint with skip :auth"

        # Checks the format at configure; the route is checked by attached, once the app has its routes.
        # The provider's tokens stay in the session for refresh and logout, never in the principal.
        TOKENS = "tokens"

        def self.check_path!(value)
          return value if value.is_a?(String) && LOCAL_PATH.match?(value)

          raise ArgumentError, format(BAD_PATH_MESSAGE, value: value.inspect)
        end

        def self.attached(app, login_path)
          plugin = app.plugins.find { |item| item.class.plugin_name == OIDC_PLUGIN }
          raise ArgumentError, MISSING_PLUGIN_MESSAGE unless plugin

          check_route!(app, login_path)
          new(login_path:, session_login: plugin.session_login)
        end

        def self.check_route!(app, login_path)
          endpoint = endpoint_at(app, login_path)
          return if endpoint&.skipped_plugins&.include?(AUTH_PLUGIN)

          raise ArgumentError, format(NO_ROUTE_MESSAGE, path: login_path)
        end

        def self.endpoint_at(app, path)
          router = Boto::Router.new
          app.endpoints.each { |endpoint| router.add(*app.route_for(endpoint), endpoint) }
          router.compile.match(Boto::Router::VERB_GET, path)&.target
        end

        private_class_method :check_route!, :endpoint_at

        def initialize(login_path:, session_login:)
          @login_path = login_path.dup.freeze
          @session_login = session_login
        end

        # Symbol keys and frozen, as the bearer principal is. The session holds JSON, so the keys come as Strings.
        def principal(env)
          session = env[Boto::Plugins::Sessions::SESSION_ENV]
          login = @session_login.current(session) if session
          symbolize(login.except(TOKENS)) if login
        end

        # The redirect for a browser, the 401 for the rest. The challenge is sent only when bearer tokens are too.
        def response(env, challenge)
          return login_redirect(env) if Boto::App::HtmlPreference.html?(env[ACCEPT_KEY])

          Boto::Problem.response(Boto::Error::Unauthorized::STATUS, headers: unauthorized_headers(env, challenge))
        end

        private

        def symbolize(login)
          login.to_h { |key, value| [key.to_sym, value.is_a?(Hash) ? symbolize(value) : value] }.freeze
        end

        def login_redirect(env)
          location = "#{@login_path}?#{Rack::Utils.build_query(RETURN_TO_PARAM => return_to(env))}"
          Boto::App::ResponseBuilder.redirect_response(Boto::Endpoint::Redirect.new(location:, status: LOGIN_STATUS),
                                                       env)
        end

        # Without SCRIPT_NAME: the callback's redirect_to adds it back.
        def return_to(env)
          path = env[PATH_KEY].to_s
          path = ROOT_PATH if path.empty?
          query = env[QUERY_KEY].to_s
          query.empty? ? path : "#{path}?#{query}"
        end

        def unauthorized_headers(env, challenge)
          headers = { LOGIN_HEADER => "#{env[SCRIPT_NAME_KEY]}#{@login_path}" }
          challenge ? headers.merge(CHALLENGE_HEADER => challenge) : headers
        end
      end
    end
  end
end
