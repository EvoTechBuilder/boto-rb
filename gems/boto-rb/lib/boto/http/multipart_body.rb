# frozen_string_literal: true

require "rack/multipart"

module Boto
  # Reads multipart/form-data bodies: fields stay as params, each file becomes a Boto::FormFile whose type is sniffed.
  module MultipartBody
    MEDIA_TYPE = "multipart/form-data"
    RACK_INPUT = "rack.input"
    TEMPFILE_FACTORY = "rack.multipart.tempfile_factory"
    FILE_KEY = :tempfile
    EXTENSION_SEPARATOR = "."
    BAD_BODY_MESSAGE = "invalid multipart body"

    # Returns [params, tempfiles]. The caller must cleanup(tempfiles) once the files are no longer needed.
    def self.parse(env, max_size:, extra_types:)
      tempfiles = []
      check_media_type!(env["CONTENT_TYPE"])
      check_declared_length!(env["CONTENT_LENGTH"], max_size)
      params = read_params(env, max_size, tempfiles)
      [convert(params, extra_types), tempfiles]
    rescue StandardError
      cleanup(tempfiles)
      raise
    end

    def self.cleanup(tempfiles)
      tempfiles.each(&:close!)
    end

    def self.check_media_type!(content_type)
      media_type = content_type.to_s.partition(";").first.strip.downcase
      raise Boto::Error::UnsupportedMediaType.new("body must be #{MEDIA_TYPE}") unless media_type == MEDIA_TYPE
    end

    def self.check_declared_length!(content_length, max_size)
      return if content_length.nil? || content_length.to_i <= max_size

      raise Boto::Error::PayloadTooLarge
    end

    # Every tempfile Rack creates goes through the factory, so tempfiles of a failed parse are still reachable.
    def self.read_params(env, max_size, tempfiles)
      env[RACK_INPUT] = LimitedInput.new(env[RACK_INPUT], max_size)
      env[TEMPFILE_FACTORY] = tempfile_factory(tempfiles)
      Rack::Multipart.parse_multipart(env) || {}
    rescue Rack::BadRequest, EOFError
      raise Boto::Error::BadRequest.new(BAD_BODY_MESSAGE)
    end

    def self.tempfile_factory(tempfiles)
      lambda do |filename, content_type|
        Rack::Multipart::Parser::TEMPFILE_FACTORY.call(filename, content_type).tap { tempfiles << _1 }
      end
    end

    def self.convert(params, extra_types)
      params.transform_values { |value| convert_value(value, extra_types) }
    end

    def self.convert_value(value, extra_types)
      case value
      when Array then value.map { |item| convert_value(item, extra_types) }
      when Hash then value.key?(FILE_KEY) ? to_form_file(value, extra_types) : value
      else value
      end
    end

    def self.to_form_file(part, extra_types)
      content_type = sniffed_type(part, extra_types)
      FormFile.from_rack(part, content_type:)
    end

    def self.sniffed_type(part, extra_types)
      detected = FormFile::Sniffer.detect(part[FILE_KEY], filename: part[:filename], extra_types:)
      extension_allowed?(detected, part[:filename], extra_types) ? detected : nil
    end

    # A declared type with extensions only counts when the name ends with one of them.
    def self.extension_allowed?(detected, filename, extra_types)
      extra = extra_types.find { |type| type.mime == detected }
      return true if extra.nil? || extra.extensions.empty?

      extra.extensions.include?(extension_of(filename))
    end

    def self.extension_of(filename)
      File.extname(filename.to_s).delete_prefix(EXTENSION_SEPARATOR).downcase
    end

    private_class_method :check_media_type!, :check_declared_length!, :read_params, :tempfile_factory,
                         :convert, :convert_value, :to_form_file, :sniffed_type, :extension_allowed?,
                         :extension_of
  end
end
