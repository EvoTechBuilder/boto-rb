# frozen_string_literal: true

module Boto
  class Stream
    # What an SSE endpoint returns from `stream`: the block and the subscriptions it adopted. The App runs the block
    # only after a slot is reserved, so a refused request never runs it.
    Pending = Data.define(:subscriptions, :block) do
      # The request's own list, so a subscription the block opens later is in it too and closes with the stream.
      def live_subscriptions(env)
        live = env[Boto::PubSub::Helpers::SUBSCRIPTIONS_KEY] ||= []
        live.concat(subscriptions - live)
      end
    end
  end
end
