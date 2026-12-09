# frozen_string_literal: true

module Boto
  class Credentials
    # The master key has the wrong format, or the file cannot be decrypted with it.
    class InvalidKey < App::BootError; end
  end
end
