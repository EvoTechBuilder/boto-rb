# frozen_string_literal: true

module Boto
  module Web
    # The key helpers live in boto-rb-security (the session plugin needs them too); this name stays for the web callers.
    SecretKey = Boto::Security::SecretKey
  end
end
