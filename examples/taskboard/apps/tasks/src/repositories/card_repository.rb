# frozen_string_literal: true

class Tasks::CardRepository < Boto::Repository
  entity Tasks::Card
  table :cards

  # ILIKE is case-insensitive on SQLite and Postgres. The builder escapes % and _ in the text, so they match themselves.
  def search(board_id:, text:, column_id: nil)
    scope = query.where(board_id:)
    scope = scope.where(column_id:) if column_id
    scope.where(query[:title].contains(text) | query[:description].contains(text)).order(:position, :id).all
  end
end
