# frozen_string_literal: true

# Public on purpose: the demo accounts exist only with BOTO_DEMO=1 and reach nothing but the demo tickets.
module Tickets::Demo::Accounts
  ENV_KEY = "BOTO_DEMO"
  ENABLED_VALUE = "1"
  CUSTOMER_EMAIL = "customer@helpdesk.example"
  CUSTOMER_PASSWORD = "demo-customer-2026"
  AGENT_EMAIL = "agent@helpdesk.example"
  AGENT_PASSWORD = "demo-agent-2026"
  ALL = [
    { role: "customer", login: CUSTOMER_EMAIL, password: CUSTOMER_PASSWORD,
      where: "POST /auth/login, then Bearer on GET /tickets" },
    { role: "agent", login: AGENT_EMAIL, password: AGENT_PASSWORD,
      where: "POST /auth/login, then Bearer on GET /queue" }
  ].map(&:freeze).freeze

  def self.all = ALL

  # env is the app's Boto::Env (or any hash-like with []), so tests pass their own.
  def self.enabled?(env) = env[ENV_KEY] == ENABLED_VALUE
end
