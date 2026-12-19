# frozen_string_literal: true

module Boto
  module OAuth2
    # A URL the gem composes for a provider redirect. redirect_to takes it through boto_redirect_location, so an
    # application cannot send a URL out by handing over a plain string.
    class ExternalUrl
      private_class_method :new

      # Internal API: the gem calls it with URLs it composed from the provider's configuration, never from user input.
      def self.build(url)
        raise ArgumentError, "external url must be http or https" unless URI(url.to_s).is_a?(URI::HTTP)

        new(url.to_s)
      end

      def initialize(url)
        @url = url.dup.freeze
      end

      def boto_redirect_location = @url

      def to_s = @url
    end
  end
end
