# frozen_string_literal: true

require "boto"
require "zeitwerk"

loader = Zeitwerk::Loader.for_gem_extension(Boto)
loader.setup

module Boto
  # The monitor agent of the :telemetry plugin: request series, traces, errors and runtime, shipped in batches.
  module Telemetry
  end
end
