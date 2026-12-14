# frozen_string_literal: true

module Boto
  module Storage
    # put and delete refuse to run inside a transaction: slow IO would hold the connection, and a rollback would
    # leave the file behind. The test transaction is allowed, as it is for publish.
    module TransactionGuard
      MESSAGE = "storage put and delete cannot run inside a transaction: store after the commit"

      def self.check!
        mark = Fiber[Boto::Concurrency::TRANSACTION_KEY]
        raise TransactionError, MESSAGE if mark && mark != Boto::Concurrency::TEST_TRANSACTION
      end
    end
  end
end
