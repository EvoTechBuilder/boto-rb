# frozen_string_literal: true

require "rack/utils"

module Boto
  # Reads application/x-www-form-urlencoded bodies into the nested hash that Rack builds for them.
  # The result is cached in the env under Rack's own keys, so a middleware that already read the form
  # (the :csrf token) is reused instead of reading an input that is already consumed.
  module FormBody
    MEDIA_TYPE = "application/x-www-form-urlencoded"
    FORM_HASH_KEY = "rack.request.form_hash"
    FORM_INPUT_KEY = "rack.request.form_input"
    RACK_INPUT = "rack.input"
    BAD_BODY_MESSAGE = "invalid form body"
    PARSE_ERRORS = [
      Rack::Utils::InvalidParameterError, Rack::Utils::ParameterTypeError,
      Rack::QueryParser::ParamsTooDeepError, Rack::QueryParser::QueryLimitError
    ].freeze

    def self.form_content_type?(content_type)
      content_type.to_s.partition(";").first.strip.downcase == MEDIA_TYPE
    end

    def self.parse(env, limit: RequestBody::DEFAULT_LIMIT)
      return env[FORM_HASH_KEY] if reusable?(env)

      form = decode(RequestBody.read(env, limit: limit))
      env[FORM_HASH_KEY] = form
      env[FORM_INPUT_KEY] = env[RACK_INPUT]
      form
    end

    # Rack 3.2 caches the form without recording its input, so a missing form_input still means this request's body.
    def self.reusable?(env)
      return false unless env.key?(FORM_HASH_KEY)

      input = env[FORM_INPUT_KEY]
      input.nil? || input.equal?(env[RACK_INPUT])
    end

    def self.decode(raw)
      Rack::Utils.parse_nested_query(raw)
    rescue *PARSE_ERRORS
      raise Boto::Error::BadRequest.new(BAD_BODY_MESSAGE)
    end

    private_class_method :reusable?, :decode
  end
end
