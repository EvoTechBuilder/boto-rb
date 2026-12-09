# frozen_string_literal: true

module Boto
  module OpenAPI
    # The cookies of an endpoint in its document: each read cookie is an optional cookie parameter, and the
    # written ones are described in the Set-Cookie header of the success response.
    module Cookies
      EXTENSION = "x-boto-cookies"
      HEADER = "Set-Cookie"
      STRING_SCHEMA = { "type" => "string" }.freeze
      LINE_SEPARATOR = "\n"
      ATTRIBUTE_SEPARATOR = "; "

      def self.parameters(names)
        names.map do |name|
          { "name" => name, "in" => COOKIE_LOCATION, "required" => false, "schema" => STRING_SCHEMA }
        end
      end

      def self.headers(written)
        lines = written.map { |name, options| attributes(name, options) }
        { HEADER => { "description" => lines.join(LINE_SEPARATOR), "schema" => STRING_SCHEMA } }
      end

      # Only the attributes the browser receives: the defaults merged with the declared options. secure
      # is left out unless declared, because its default depends on the environment.
      def self.attributes(name, options)
        effective = Boto::Endpoint::Cookies::DEFAULTS.merge(options)
        parts = [name]
        parts << "HttpOnly" if effective[:http_only]
        parts << "Secure" if effective[:secure]
        parts << "SameSite=#{effective[:same_site].to_s.capitalize}" if effective[:same_site]
        parts << "Path=#{effective[:path]}" if effective[:path]
        parts << "Domain=#{effective[:domain]}" if effective[:domain]
        parts.join(ATTRIBUTE_SEPARATOR)
      end
    end
  end
end
