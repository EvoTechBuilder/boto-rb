# frozen_string_literal: true

module Shop
  module Views
    module KitTags
      class Index < Boto::View
        state :extra, Boto::Boolean, default: false
        state :count, Integer, default: 0
        state :names, [String], default: %w[Ana Bia]

        action def bump
          self.count = count + 1
        end

        action def drop_first
          self.names = names.drop(1)
        end
      end
    end
  end
end
