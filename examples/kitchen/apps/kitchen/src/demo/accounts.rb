# frozen_string_literal: true

# Public on purpose: the demo accounts exist only with BOTO_DEMO=1 and open nothing but the demo menu and orders.
module Kitchen::Demo::Accounts
  ENV_KEY = "BOTO_DEMO"
  ENABLED_VALUE = "1"
  PASSWORD = "demo-password-2026"
  ALL = [
    { role: "waiter", login: "waiter@kitchen.example", password: PASSWORD },
    { role: "cook", login: "cook@kitchen.example", password: PASSWORD }
  ].map(&:freeze).freeze

  def self.all = ALL

  # env is the app's Boto::Env (or any hash-like with []), so tests pass their own.
  def self.enabled?(env) = env[ENV_KEY] == ENABLED_VALUE

  # What the pages show: the accounts while the demo is on, none otherwise.
  def self.listed(env) = enabled?(env) ? ALL : []
end
