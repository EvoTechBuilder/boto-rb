# frozen_string_literal: true

module WebAppProject
  module Views
    # Fixture: its mount raises, so a test sees it when a stream opens (the channels must not need the mount).
    class Watched < Boto::View
      subscribe { ["orders:#{id}"] }

      def mount(_value) = raise("mount must not run to open the stream")
    end
  end
end
