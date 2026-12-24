# frozen_string_literal: true

module Boto
  class Job
    # Turns one item into another. Returning nil drops the item; a failed Result counts for skip_on and retry_on.
    class ItemProcessor
      include BatchPart

      def process(_item) = must_implement(:process)
    end
  end
end
