# frozen_string_literal: true

require "json"
require "rack/request"

module Boto
  module ManagementUi
    class Panel
      # GET / of the gateway, answered before routing: a status document, with the panel link when the panel is on.
      class Home
        PATH = "/"
        STATUS = "up"
        READ_METHODS = %w[GET HEAD].freeze
        OK = 200

        def self.request?(env) = READ_METHODS.include?(env["REQUEST_METHOD"]) && env["PATH_INFO"] == PATH

        def initialize(panel:)
          @panel = panel
        end

        def call(env)
          body = JSON.generate(document(Rack::Request.new(env).base_url))
          [OK, { "content-type" => Panel::JSON_TYPE, "cache-control" => Panel::NO_STORE }, [body]]
        end

        def document(base_url)
          return { status: STATUS } unless @panel

          { status: STATUS, panel: "#{base_url}#{Panel::PATH}" }
        end
      end
    end
  end
end
