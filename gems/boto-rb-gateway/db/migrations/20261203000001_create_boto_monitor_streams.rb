# frozen_string_literal: true

# The SSE stream sums of each route in each minute. The reasons and the duration buckets are JSON text, as the
# buckets of the series. Like the series, there is no unique index: two workers may insert the same key at once,
# and the queries sum the rows of a key.
Boto::Migration.define do
  create_table :boto_monitor_streams, timestamps: false do |t|
    t.string :service, size: 128, null: false
    t.time :minute, null: false
    t.string :route, size: 512, null: false
    t.bigint :opened, null: false
    t.bigint :resumed, null: false
    t.bigint :events_sent, null: false
    t.bigint :serialization_failures, null: false
    t.bigint :write_failures, null: false
    t.bigint :overflows, null: false
    t.text :rejected, null: false
    t.text :closed, null: false
    t.bigint :duration_count, null: false
    t.float :duration_sum, null: false
    t.text :duration_buckets, null: false
    t.index %i[service minute]
  end
end
