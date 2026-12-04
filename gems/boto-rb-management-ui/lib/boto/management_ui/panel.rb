# frozen_string_literal: true

module Boto
  module ManagementUi
    # Rack app for the panel. Read-only: GET and HEAD, the page is built on each request.
    # base is where the panel lives: "/_boto" under the gateway (the default), "" at the root of the management UI.
    # The monitor's JSON api sits under <base>/monitor; monitor_api is called per request, so the store opens on use.
    class Panel
      PATH = "/_boto"
      ASSETS_DIR = File.join(__dir__, "assets")
      # Fixed lists, never built from a request: the order is the order the code runs in the browser.
      SCRIPT_PARTS = %w[constants dom format api services panes traces runtime spa charts main].freeze
      STYLESHEET_PARTS = %w[base layout services tables tabs monitor_layout monitor_tables service_view errors traces spa
                            gateway].freeze
      TEMPLATE_FILE = File.join(__dir__, "panel.html.erb")
      READ_METHODS = %w[GET HEAD].freeze
      ALLOW = "GET, HEAD"
      HTML_TYPE = "text/html; charset=utf-8"
      JSON_TYPE = "application/json; charset=utf-8"
      CSS_TYPE = "text/css; charset=utf-8"
      SCRIPT_TYPE = "text/javascript; charset=utf-8"
      TEXT_TYPE = "text/plain; charset=utf-8"
      NO_STORE = "no-store"

      # Every path the panel answers, built from its base. An empty base serves the HTML at "/".
      Paths = Data.define(:html, :json, :css, :script, :monitor) do
        def self.for(base)
          new(html: base.empty? ? "/" : base, json: "#{base}/services.json", css: "#{base}/panel.css",
              script: "#{base}/monitor.js", monitor: "#{base}/monitor")
        end
      end

      # Either the gateway's own panel (gateway: and mounts:) or a run's panel (context:, every app of the run).
      def initialize(gateway: nil, mounts: nil, context: nil, env_name:, monitor_api:,
                     retention: MonitorSetup::DEFAULT_RETENTION, base: PATH,
                     stylesheet: Panel.stylesheet,
                     script: Panel.script,
                     html: HtmlView.new(HtmlView.template))
        @gateway = gateway
        @mounts = mounts
        @context = context
        @env_name = env_name
        @monitor_api = monitor_api
        @retention = retention
        @paths = Paths.for(base)
        @stylesheet = stylesheet.freeze
        @script = script.freeze
        @html = html
      end

      def call(env)
        return method_not_allowed unless READ_METHODS.include?(env["REQUEST_METHOD"])

        case env["PATH_INFO"]
        when @paths.html then html(env)
        when @paths.json then json(env)
        when @paths.css then asset(CSS_TYPE, @stylesheet)
        when @paths.script then asset(SCRIPT_TYPE, @script)
        else monitor_or_not_found(env)
        end
      end

      # The monitor script: its parts joined inside one IIFE. The header comment stays outside it.
      def self.script
        body = SCRIPT_PARTS.map { |part| read_asset("monitor", part, "js") }.join
        "#{read_asset("monitor", "header", "js")}(function () {\n  \"use strict\";\n\n#{body}})();\n"
      end

      def self.stylesheet
        STYLESHEET_PARTS.map { |part| read_asset("panel", part, "css") }.join
      end

      def self.read_asset(folder, name, extension)
        File.read(File.join(ASSETS_DIR, folder, "#{name}.#{extension}"), encoding: Encoding::UTF_8)
      end
      private_class_method :read_asset

      private

      def html(env)
        [200, { "content-type" => HTML_TYPE, "cache-control" => NO_STORE }, [@html.render(page(env))]]
      end

      def json(env)
        [200, { "content-type" => JSON_TYPE, "cache-control" => NO_STORE }, [JsonView.render(page(env))]]
      end

      def asset(type, body)
        [200, { "content-type" => type }, [body]]
      end

      def page(env)
        host = env["HTTP_HOST"]
        base = env["SCRIPT_NAME"].to_s
        if @context
          return Page.for_context(context: @context, env_name: @env_name, host: host, base: base,
                                  retention: @retention, paths: @paths)
        end

        Page.build(gateway_app: @gateway, mounts: @mounts, env_name: @env_name, host: host, base: base,
                   retention: @retention, paths: @paths)
      end

      def monitor_or_not_found(env)
        path = env["PATH_INFO"].to_s
        return text(404, "Not Found") unless path.start_with?("#{@paths.monitor}/")

        @monitor_api.call.call(monitor_env(env, path))
      end

      # The monitor api takes PATH_INFO relative to its mount point and SCRIPT_NAME as the mount point.
      def monitor_env(env, path)
        env.merge("SCRIPT_NAME" => "#{env["SCRIPT_NAME"]}#{@paths.monitor}",
                  "PATH_INFO" => path.delete_prefix(@paths.monitor))
      end

      def method_not_allowed
        [405, { "content-type" => TEXT_TYPE, "allow" => ALLOW }, ["Method Not Allowed"]]
      end

      def text(status, body)
        [status, { "content-type" => TEXT_TYPE }, [body]]
      end
    end
  end
end
