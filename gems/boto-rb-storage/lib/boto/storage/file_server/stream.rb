# frozen_string_literal: true

module Boto
  module Storage
    class FileServer
      # Body for an IO without a path: read in blocks, so a large object never sits in memory whole.
      class Stream
        CHUNK_SIZE = 64 * 1024

        def initialize(io)
          @io = io
        end

        def each
          while (chunk = @io.read(CHUNK_SIZE))
            yield chunk
          end
        end

        def close
          @io.close
        end
      end
    end
  end
end
