# frozen_string_literal: true

require "date"
require "time"

module Boto
  # One API version, mounted under /vN. Found from the endpoint folders (endpoints/vN/) and marked
  # deprecated by `app.api_version` in config/app.rb.
  class ApiVersion < Data.define(:name, :number, :deprecated, :sunset)
    NAMESPACE_SEPARATOR = "::"
    FOLDER_PATTERN = /\AV(\d+)\z/
    DECLARED_PATTERN = /\Av[1-9]\d*\z/
    NAME_MESSAGE = "invalid api version %<name>s: use v1, v2, ..."
    DEPRECATED_MESSAGE = "api_version %<name>s: deprecated must be true or false"
    SUNSET_WITHOUT_DEPRECATED_MESSAGE = "api_version %<name>s: sunset needs deprecated: true"
    SUNSET_MESSAGE = "api_version %<name>s: sunset must be an ISO 8601 date (YYYY-MM-DD)"
    BOOLEANS = [true, false].freeze
    NUMBER_PREFIX = "v"
    DEPRECATION_HEADER = "deprecation"
    SUNSET_HEADER = "sunset"
    DEPRECATED_VALUE = "true"

    # The version symbol (:v2) of an endpoint class named Project::V2::..., or nil when it has no version folder.
    def self.of(endpoint, namespace)
      folder = endpoint.name.delete_prefix("#{namespace.name}#{NAMESPACE_SEPARATOR}").split(NAMESPACE_SEPARATOR).first
      return unless FOLDER_PATTERN.match?(folder.to_s)

      folder.downcase.to_sym
    end

    def self.check_declaration!(name, deprecated:, sunset:)
      raise ArgumentError, format(NAME_MESSAGE, name: name.inspect) unless DECLARED_PATTERN.match?(name.to_s)
      raise ArgumentError, format(DEPRECATED_MESSAGE, name: name) unless BOOLEANS.include?(deprecated)
      return if sunset.nil?

      raise ArgumentError, format(SUNSET_WITHOUT_DEPRECATED_MESSAGE, name: name) unless deprecated

      parse_sunset!(name, sunset)
    end

    def self.parse_sunset!(name, sunset)
      raise ArgumentError, format(SUNSET_MESSAGE, name: name) unless sunset.is_a?(String)

      Date.iso8601(sunset)
    rescue Date::Error
      raise ArgumentError, format(SUNSET_MESSAGE, name: name)
    end

    def self.build(name, deprecated: false, sunset: nil)
      new(name: name, number: name.to_s.delete_prefix(NUMBER_PREFIX).to_i, deprecated: deprecated,
          sunset: sunset && parse_sunset!(name, sunset))
    end

    # Headers added to the responses of a deprecated version; nil when it is not deprecated.
    def deprecation_headers
      return unless deprecated

      headers = { DEPRECATION_HEADER => DEPRECATED_VALUE }
      headers[SUNSET_HEADER] = Time.utc(sunset.year, sunset.month, sunset.day).httpdate if sunset
      headers.freeze
    end
  end
end
