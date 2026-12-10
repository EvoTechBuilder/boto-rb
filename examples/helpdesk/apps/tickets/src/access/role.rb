# frozen_string_literal: true

# The role of a signed-in principal, read from the token claims. Endpoints ask it through authorize.
module Tickets::Access::Role
  CUSTOMER = "customer"
  AGENT = "agent"

  def self.customer?(principal) = principal[:role] == CUSTOMER

  def self.agent?(principal) = principal[:role] == AGENT
end
