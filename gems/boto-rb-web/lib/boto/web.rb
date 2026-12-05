# frozen_string_literal: true

require "boto"
require "boto/security"
require "zeitwerk"

loader = Zeitwerk::Loader.for_gem_extension(Boto)
loader.setup

module Boto
  # Stateful views: server-rendered pages whose state and actions run in the browser.
  module Web
  end
end
