# frozen_string_literal: true

# One row per service: when its last batch with jobs came and whether its panel accepts actions, and the newest queue
# snapshot as JSON text. The snapshot changes only for a newer "at", in one conditional UPDATE, so two workers never
# leave an older one in place. A service that stops sending is purged with its row.
Boto::Migration.define do
  create_table :boto_monitor_jobs, timestamps: false do |t|
    t.string :service, size: 128, null: false
    t.time :seen_at, null: false
    t.boolean :panel_actions, null: false, default: false
    t.time :snapshot_at, null: true
    t.text :snapshot, null: true
    t.index %i[service], unique: true
    t.index %i[seen_at]
  end
end
