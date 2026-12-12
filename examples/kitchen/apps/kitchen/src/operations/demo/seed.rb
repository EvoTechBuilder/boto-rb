# frozen_string_literal: true

# Idempotent: running it again keeps the same rows. The menu is always seeded; the demo accounts only with BOTO_DEMO=1,
# and each run resets their password to the demo one.
class Kitchen::Demo::Seed < Boto::Operation
  repositories :dish_repository, :user_repository
  # Prices in reais; prep_minutes is the time the station needs for one unit.
  DISHES = [
    { name: "Costela ao fogo", station: "grill", price: BigDecimal("58.00"), prep_minutes: 25 },
    { name: "Frango na brasa", station: "grill", price: BigDecimal("38.00"), prep_minutes: 20 },
    { name: "Salada caesar", station: "cold", price: BigDecimal("29.00"), prep_minutes: 8 },
    { name: "Carpaccio", station: "cold", price: BigDecimal("42.00"), prep_minutes: 10 },
    { name: "Ceviche", station: "cold", price: BigDecimal("46.50"), prep_minutes: 12 },
    { name: "Limonada suíça", station: "drinks", price: BigDecimal("14.00"), prep_minutes: 5 },
    { name: "Caipirinha", station: "drinks", price: BigDecimal("22.00"), prep_minutes: 6 },
    { name: "Café coado", station: "drinks", price: BigDecimal("8.00"), prep_minutes: 3 }
  ].map(&:freeze).freeze

  def initialize(env:)
    super()
    @env = env
  end

  def call
    DISHES.each { |entry| seed_dish(entry) }
    Kitchen::Demo::Accounts.all.each { |account| seed_account(account) } if Kitchen::Demo::Accounts.enabled?(@env)
    success
  end

  private

  def seed_dish(entry)
    return if dish_repository.find_by(:name, entry[:name])

    dish_repository.create(**entry)
  end

  def seed_account(account)
    attrs = { password_digest: Boto::Security::Password.hash(account[:password]), role: account[:role], demo: true }
    user = user_repository.find_by(:email, account[:login])
    return user_repository.update(user.id, **attrs) if user

    user_repository.create(email: account[:login], **attrs)
  end
end
