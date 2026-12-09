# frozen_string_literal: true

module Boto
  class Credentials
    # A read of credentials whose file exists but whose master key is missing.
    class MissingKey < App::BootError; end
  end
end
