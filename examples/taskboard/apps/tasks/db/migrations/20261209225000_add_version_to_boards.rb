# frozen_string_literal: true

# The version counts the card changes of a board: it is the id of each event, the cursor of the stream's snapshot.
Boto::Migration.define do
  alter_table :boards do |t|
    t.add :version, :integer
  end
end
