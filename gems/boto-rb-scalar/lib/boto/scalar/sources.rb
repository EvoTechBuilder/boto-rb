# frozen_string_literal: true

module Boto
  module Scalar
    # One Scalar source per OpenAPI document, for the version dropdown. The first document is the newest version
    # and the default one; the complete document comes last.
    class Sources
      ALL_TITLE = "All versions"
      ALL_SLUG = "all"
      DEPRECATED_SUFFIX = " (deprecated)"

      def initialize(documents:, prefix: "")
        @documents = documents
        @prefix = prefix
      end

      def to_a
        @documents.each_with_index.map do |document, index|
          document[:name].nil? ? all_source(document) : version_source(document, default: index.zero?)
        end
      end

      private

      def version_source(document, default:)
        { title: version_title(document), slug: document[:name], url: url_for(document), default: default }
      end

      def version_title(document)
        return document[:name] unless document[:deprecated]

        "#{document[:name]}#{DEPRECATED_SUFFIX}"
      end

      def all_source(document)
        { title: ALL_TITLE, slug: ALL_SLUG, url: url_for(document), default: false }
      end

      def url_for(document)
        "#{@prefix}#{document[:path]}"
      end
    end
  end
end
