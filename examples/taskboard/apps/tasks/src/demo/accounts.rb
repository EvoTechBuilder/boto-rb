# frozen_string_literal: true

# Public on purpose: the demo accounts exist only with BOTO_DEMO=1 and reach nothing but the demo data.
module Tasks::Demo::Accounts
  ENV_KEY = "BOTO_DEMO"
  ENABLED_VALUE = "1"
  ALL = [
    { name: "Demo member", role: "board member", login: "demo@taskboard.example",
      password: "demo-password-2026", where: "board spa and API" }
  ].map(&:freeze).freeze

  def self.all = ALL

  # env is the app's Boto::Env (or any hash-like with []), so tests pass their own.
  def self.enabled?(env) = env[ENV_KEY] == ENABLED_VALUE
end
