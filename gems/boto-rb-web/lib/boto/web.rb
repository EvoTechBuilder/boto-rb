# frozen_string_literal: true

require "boto"
require "boto/security"
require "zeitwerk"

loader = Zeitwerk::Loader.for_gem_extension(Boto)
loader.inflector.inflect("ui" => "UI")
loader.setup

module Boto
  # Stateful views: server-rendered pages whose state and actions run in the browser.
  module Web
  end
end

# The core builds each project's app with this extension once it is loaded (see Boto::AppExtensions).
Boto::AppExtensions.register(Boto::Web::AppExtension.new)
