# frozen_string_literal: true

require "json"

module Boto
  module Gateway
    # GET / of the gateway, answered before routing: a status document, with the management ui link when the run set it.
    class Home
      PATH = "/"
      STATUS = "up"
      MANAGEMENT_URL_VARIABLE = "BOTO_MANAGEMENT_URL"
      READ_METHODS = %w[GET HEAD].freeze
      OK = 200
      JSON_TYPE = "application/json; charset=utf-8"
      NO_STORE = "no-store"

      def self.request?(env) = READ_METHODS.include?(env["REQUEST_METHOD"]) && env["PATH_INFO"] == PATH

      def initialize(management_url:)
        @management_url = management_url
      end

      def call(_env)
        [OK, { "content-type" => JSON_TYPE, "cache-control" => NO_STORE }, [JSON.generate(document)]]
      end

      def document
        return { status: STATUS } if @management_url.to_s.empty?

        { status: STATUS, panel: @management_url }
      end
    end
  end
end
