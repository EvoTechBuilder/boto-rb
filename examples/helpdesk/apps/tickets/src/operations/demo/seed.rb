# frozen_string_literal: true

# Idempotent: running it again keeps the same demo accounts and resets their passwords.
class Tickets::Demo::Seed < Boto::Operation
  repository :user_repository

  def initialize(env:)
    super()
    @env = env
  end

  def call
    return failure(:demo_disabled, "set BOTO_DEMO=1 to seed the demo accounts") unless demo_enabled?

    seed_user(Tickets::Demo::Accounts::CUSTOMER_EMAIL, Tickets::Demo::Accounts::CUSTOMER_PASSWORD,
              role: "customer", name: "Cliente demo")
    seed_user(Tickets::Demo::Accounts::AGENT_EMAIL, Tickets::Demo::Accounts::AGENT_PASSWORD,
              role: "agent", name: "Atendente demo")
  end

  private

  def demo_enabled? = Tickets::Demo::Accounts.enabled?(@env)

  def seed_user(email, password, role:, name:)
    attrs = { name:, role:, password_digest: Boto::Security::Password.hash(password), demo: true }
    user = user_repository.find_by(:email, email)
    return user_repository.update(user.id, **attrs) if user

    user_repository.create(email:, **attrs)
  end
end
