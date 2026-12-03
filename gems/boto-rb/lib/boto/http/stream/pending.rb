# frozen_string_literal: true

module Boto
  class Stream
    # What an SSE endpoint returns from `stream`: the block and the subscriptions it adopted. The App runs the block
    # only after a slot is reserved, so a refused request never runs it.
    Pending = Data.define(:subscriptions, :block)
  end
end
