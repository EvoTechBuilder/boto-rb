# frozen_string_literal: true

require "boto/security"

module Boto
  module ManagementUi
    # Basic auth of the panel. The users come from BOTO_MANAGEMENT_USERS as scrypt hashes, never as passwords.
    class PasswordAuth < Boto::Authentication::Basic
      # Verified for an unknown user, so a miss takes about as long as a wrong password (same cost as the real hashes).
      UNKNOWN_USER_HASH = "$scrypt$v1$32768$8$1$XwQHx/ukhAHdHxDejScEIQ==$Bd5iMo+gcO9vn6m8K6LC9Z1m6WZn9CIk1ejafleNnTY="

      def authenticate(user, password)
        verified = Boto::Security::Password.verify(password, @users.fetch(user, UNKNOWN_USER_HASH))
        { user: user }.freeze if verified && @users.key?(user)
      end

      private

      def configure(users:, realm: DEFAULT_REALM, max_failures: Boto::Security::LoginThrottle::LIMIT)
        @users = users.dup.freeze
        @throttle = build_throttle(max_failures)
        @challenge = %(Basic realm="#{realm}").freeze
        @security_scheme = SECURITY_SCHEME
      end
    end
  end
end
