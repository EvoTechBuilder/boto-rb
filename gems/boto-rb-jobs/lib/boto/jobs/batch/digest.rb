# frozen_string_literal: true

require "digest"
require "json"

module Boto
  module Jobs
    module Batch
      # The identity of a batch's params: the SHA256 of their JSON, with the keys sorted at every level, so the same
      # params give the same digest whatever order they were written in. Array order is kept: it is data.
      module Digest
        module_function

        def call(hash) = ::Digest::SHA256.hexdigest(JSON.generate(sorted(hash)))

        def sorted(value)
          case value
          when Hash then value.sort_by { |key, _| key.to_s }.to_h { |key, item| [key.to_s, sorted(item)] }
          when Array then value.map { sorted(it) }
          else value
          end
        end
      end
    end
  end
end
