# frozen_string_literal: true

class Tasks::BoardRepository < Boto::Repository
  entity Tasks::Board
  table :boards
end
