# frozen_string_literal: true

module Boto
  module ManagementUi
    class JobRequest
      # The checks that keep another page from making the panel act: the X-Boto-Panel header (a cross-site form cannot
      # send it), the Origin, which must be the Host the request came to, and in development the Host itself, so a DNS
      # rebinding name is refused even with a matching Origin. Returns the reason of a refusal, or nil.
      class Guard
        PANEL_HEADER = "HTTP_X_BOTO_PANEL"
        PANEL_VALUE = "1"
        LOOPBACK = %w[localhost 127.0.0.1 [::1]].freeze
        WILDCARDS = %w[0.0.0.0 [::]].freeze
        MESSAGES = { panel: "missing X-Boto-Panel header", origin: "cross-origin request refused",
                     host: "host not allowed" }.freeze

        # restrict_hosts: true in development, where the Host must be a loopback name or the host the run listens on.
        def initialize(dev_host: nil, restrict_hosts: false)
          @names = restrict_hosts ? allowed_names(dev_host) : nil
        end

        def refusal(env)
          return MESSAGES[:panel] unless env[PANEL_HEADER] == PANEL_VALUE
          return MESSAGES[:origin] unless same_origin?(env)
          return MESSAGES[:host] if @names && !@names.include?(host_of(env).name)

          nil
        end

        private

        def same_origin?(env)
          origin = Authority.of_origin(env["HTTP_ORIGIN"])
          !origin.nil? && origin == host_of(env)
        end

        def host_of(env) = Authority.of_host(env["HTTP_HOST"])

        # A wildcard listen address names no host of its own, so it never adds a name to the list.
        def allowed_names(dev_host)
          listen = listen_name(dev_host)
          names = LOOPBACK.dup
          names << listen if listen && !WILDCARDS.include?(listen)
          names.freeze
        end

        def listen_name(host)
          text = host.to_s
          text = "[#{text}]" if text.include?(":") && !text.start_with?("[")
          Authority.of_host(text)&.name
        end
      end
    end
  end
end
