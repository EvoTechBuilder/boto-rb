# frozen_string_literal: true

# Reads every item of a reader, in order, until it returns nil.
module BatchDrain
  def self.call(reader)
    items = []
    item = reader.read
    until item.nil?
      items << item
      item = reader.read
    end
    items
  end
end
