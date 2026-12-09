# frozen_string_literal: true

# One account per address: "Ana@Example.com " and "ana@example.com" are the same email.
module Tasks::Accounts::Email
  def self.normalize(email) = email.strip.downcase
end
