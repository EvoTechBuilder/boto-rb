# frozen_string_literal: true

# Public on purpose: the demo accounts exist only with BOTO_DEMO=1 and reach nothing but the demo data.
module Scheduling::Demo::Accounts
  ENV_KEY = "BOTO_DEMO"
  ENABLED_VALUE = "1"
  PARTNER_KEY = "demo-partner-key-2026"
  ADMIN_EMAIL = "admin@clinic.example"
  ADMIN_PASSWORD = "demo-password-2026"
  ALL = [
    { role: "partner", key: PARTNER_KEY,
      where: "header X-API-Key on the partner routes, e.g. GET /v2/doctors" },
    { role: "administrator", login: ADMIN_EMAIL, password: ADMIN_PASSWORD,
      where: "POST /admin/sessions, then Bearer on /admin/partners" }
  ].map(&:freeze).freeze

  def self.all = ALL

  # env is the app's Boto::Env (or any hash-like with []), so tests pass their own.
  def self.enabled?(env) = env[ENV_KEY] == ENABLED_VALUE
end
