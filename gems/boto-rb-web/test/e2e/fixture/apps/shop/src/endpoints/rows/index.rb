# frozen_string_literal: true

module Shop
  module Rows
    # Each row is a child counter: a new row is rendered by the browser, and the server mounts its child.
    class Index < Boto::PageEndpoint
      get "/rows"

      state :rows, [Integer], default: [1]

      action def add_row
        self.rows = rows + [rows.size + 1]
      end
    end
  end
end
