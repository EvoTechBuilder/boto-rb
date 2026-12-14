# frozen_string_literal: true

require "erb"

module Boto
  module Storage
    class FileServer
      # Headers of a served file: the type the signature recorded, a disposition that never lets a page run the
      # file in its origin, and no sniffing of the bytes or shared caching.
      module Headers
        INLINE_TYPES = %w[image/png image/jpeg image/gif image/webp image/avif application/pdf text/plain].freeze
        INLINE_PREFIXES = %w[audio/ video/].freeze
        FALLBACK_TYPE = "application/octet-stream"
        SECURITY = {
          "x-content-type-options" => "nosniff",
          "content-security-policy" => "default-src 'none'; sandbox",
          "cache-control" => "private, max-age=0"
        }.freeze

        def self.build(grant:, key:)
          type = grant[:content_type].empty? ? FALLBACK_TYPE : grant[:content_type]
          disposition = disposition_for(grant[:disposition], type)
          SECURITY.merge(
            "content-type" => type,
            "content-disposition" => content_disposition(disposition, grant[:filename], key)
          )
        end

        def self.disposition_for(requested, type)
          requested == :inline && inline?(type) ? "inline" : "attachment"
        end

        def self.inline?(type)
          INLINE_TYPES.include?(type) || INLINE_PREFIXES.any? { |prefix| type.start_with?(prefix) }
        end

        def self.content_disposition(disposition, filename, key)
          name = filename.empty? ? File.basename(key) : filename
          "#{disposition}; filename*=UTF-8''#{ERB::Util.url_encode(name)}"
        end

        private_class_method :disposition_for, :inline?, :content_disposition
      end
    end
  end
end
