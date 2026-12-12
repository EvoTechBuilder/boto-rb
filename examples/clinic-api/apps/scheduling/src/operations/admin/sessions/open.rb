# frozen_string_literal: true

# demo_enabled comes from the endpoint: a demo administrator signs in only while BOTO_DEMO=1, and otherwise fails
# like a wrong password.
class Scheduling::Admin::Sessions::Open < Boto::Operation
  repository :administrator_repository
  # Checked when no administrator has the email, so the answer takes as long as a wrong password and does not tell
  # which emails have an account.
  UNKNOWN_ADMIN_DIGEST = Boto::Security::Password.hash(SecureRandom.hex(16))

  def initialize(input, demo_enabled:)
    super(input)
    @demo_enabled = demo_enabled
  end

  def call
    admin = administrator_repository.find_by(:email, input.email.strip.downcase)
    valid = Boto::Security::Password.verify(input.password, admin&.password_digest || UNKNOWN_ADMIN_DIGEST)
    return failure(:invalid_credentials, "invalid email or password") unless valid && admin && demo_allowed?(admin)

    admin
  end

  private

  def demo_allowed?(admin) = !admin.demo || @demo_enabled
end
