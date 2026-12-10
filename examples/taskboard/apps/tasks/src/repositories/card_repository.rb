# frozen_string_literal: true

class Tasks::CardRepository < Boto::Repository
  entity Tasks::Card
  table :cards

  # ILIKE is case-insensitive on SQLite and Postgres. The text is escaped so that % and _ match themselves.
  def self.search(board_id:, text:, column_id: nil)
    pattern = "%#{text.gsub(/[\\%_]/) { "\\#{_1}" }}%"
    query do |dataset|
      scope = dataset.where(board_id:)
      scope = scope.where(column_id:) if column_id
      scope.where(Sequel.ilike(:title, pattern) | Sequel.ilike(:description, pattern)).order(:position, :id)
    end
  end
end
