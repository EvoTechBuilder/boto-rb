# frozen_string_literal: true

module Boto
  module Jobs
    # A claimed job whose class the running code no longer defines, after a reload for example.
    class UnknownJob < Error; end
  end
end
