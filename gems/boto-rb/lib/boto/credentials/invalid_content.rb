# frozen_string_literal: true

module Boto
  class Credentials
    # The decrypted content is not a YAML mapping, or it does not parse. The message never carries the content.
    class InvalidContent < App::BootError; end
  end
end
