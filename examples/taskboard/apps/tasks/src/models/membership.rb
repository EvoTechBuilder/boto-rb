# frozen_string_literal: true

class Tasks::Membership < Boto::Model
  belongs_to :board
  belongs_to :account
end
