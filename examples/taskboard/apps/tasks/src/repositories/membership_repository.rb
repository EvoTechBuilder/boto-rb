# frozen_string_literal: true

class Tasks::MembershipRepository < Boto::Repository
  entity Tasks::Membership
  table :memberships

  def self.member?(board_id:, account_id:) = exists?(board_id:, account_id:)
end
