# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # The folder of a kind the layout does not name (jobs, steps and their parts): under src/ when the project has
      # one, at its root otherwise. The folder is the namespace too: src/jobs/send_receipt.rb is Pedidos::Jobs::SendReceipt.
      class FreeFolder < Data.define(:layout, :name)
        TEST_ROOT = "test"

        def path = layout.src? ? File.join(Boto::ProjectLayout::SRC_FOLDER, name) : name

        def test_path = File.join(TEST_ROOT, name)
      end
    end
  end
end
