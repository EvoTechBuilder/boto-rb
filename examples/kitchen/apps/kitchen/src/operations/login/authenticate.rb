# frozen_string_literal: true

# demo_enabled comes from the endpoint: a demo account signs in only while BOTO_DEMO=1, and otherwise fails like a
# wrong password.
class Kitchen::Login::Authenticate < Boto::Operation
  repository :user_repository
  # Checked when no user has the email, so the answer takes as long as a wrong password and does not tell which
  # emails have an account.
  UNKNOWN_USER_DIGEST = Boto::Security::Password.hash(SecureRandom.hex(16))

  def initialize(input, demo_enabled:)
    super(input)
    @demo_enabled = demo_enabled
  end

  def call
    user = user_repository.find_by(:email, input.email.strip.downcase)
    valid = Boto::Security::Password.verify(input.password, user&.password_digest || UNKNOWN_USER_DIGEST)
    return failure(:invalid_credentials, "invalid email or password") unless valid && user && demo_allowed?(user)

    user
  end

  private

  def demo_allowed?(user) = !user.demo || @demo_enabled
end
