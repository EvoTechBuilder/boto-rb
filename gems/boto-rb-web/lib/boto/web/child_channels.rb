# frozen_string_literal: true

module Boto
  module Web
    # The channels of the live children of a stream. The browser sends each child's path and its signed snapshot; the
    # channels are read from the snapshot's inputs here, so the browser never names one, and a tampered one is refused.
    class ChildChannels
      PATH = "path"
      SNAPSHOT = "snapshot"
      MALFORMED = "each live component needs its path and its snapshot"
      NOT_A_LIST = "the components of a live stream must be a list"
      # Each child costs a signature check: a page with more live components than this is not a real page.
      MAX_CHILDREN = 32
      TOO_MANY = "a live stream takes at most #{MAX_CHILDREN} components".freeze

      def initialize(snapshot:, child_path:)
        @snapshot = snapshot
        @child_path = child_path
      end

      # requested: the parsed components param. Answers [path, channels] for each child.
      def call(view_class, requested)
        raise Snapshot::Invalid, NOT_A_LIST unless requested.is_a?(Array)
        raise Snapshot::Invalid, TOO_MANY if requested.size > MAX_CHILDREN

        requested.map do |entry|
          path, token = read(entry)
          klass = @child_path.class_at(view_class, path)
          [path, @snapshot.load(token, component: klass).channels]
        end
      end

      private

      def read(entry)
        path = entry[PATH] if entry.is_a?(Hash)
        token = entry[SNAPSHOT] if entry.is_a?(Hash)
        raise Snapshot::Invalid, MALFORMED unless valid_path?(path) && token.is_a?(String)

        [path, token]
      end

      def valid_path?(path) = path.is_a?(Array) && path.any? && path.all?(String)
    end
  end
end
