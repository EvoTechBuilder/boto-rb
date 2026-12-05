# frozen_string_literal: true

module Shop
  module Views
    module Home
      # The index of the fixture: one link per case of the e2e specs.
      class Index < Boto::View
        get "/"
      end
    end
  end
end
