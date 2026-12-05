# frozen_string_literal: true

module Boto
  # The app extensions that gems register when they load (boto-rb-web registers its views). Boot hands them to each
  # App it builds; a gem that is not loaded contributes nothing. Same pattern as AutoPlugins: filled at require time.
  module AppExtensions
    LOCK = Mutex.new

    @registered = [].freeze

    class << self
      def register(extension)
        LOCK.synchronize { @registered = (@registered + [extension]).freeze }
      end

      def all = @registered
    end
  end
end
