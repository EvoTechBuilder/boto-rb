# frozen_string_literal: true

# demo_enabled comes from the endpoint: a demo account signs in only while BOTO_DEMO=1,
# and otherwise it fails like a wrong password.
class Tasks::Sessions::Open < Boto::Operation
  repository :account_repository
  # Checked when no account has the email, so the answer takes as long as a wrong password and does not tell which
  # emails have an account.
  UNKNOWN_ACCOUNT_DIGEST = Boto::Security::Password.hash(SecureRandom.hex(16))

  def initialize(input, demo_enabled:)
    super(input)
    @demo_enabled = demo_enabled
  end

  def call
    account = account_repository.find_by(:email, Tasks::Accounts::Email.normalize(input.email))
    valid = Boto::Security::Password.verify(input.password, account&.password_digest || UNKNOWN_ACCOUNT_DIGEST)
    return failure(:invalid_credentials) unless valid && account && demo_allowed?(account)

    account
  end

  private

  def demo_allowed?(account) = !account.demo || @demo_enabled
end
