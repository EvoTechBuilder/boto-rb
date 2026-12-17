# frozen_string_literal: true

module Boto
  class Repository
    # The instance holds no state: the compiled statements, the mapper and the connection live on the class, and
    # these readers forward to it. The class keeps them private, so __send__ with a literal symbol reaches them.
    module ClassState
      private

      def statements = self.class.__send__(:statements)
      def reader = self.class.__send__(:reader)
      def database = self.class.__send__(:database)
      def mapper = self.class.__send__(:mapper)
      def clock = self.class.clock
      def max_binds = self.class.max_binds
      def id? = self.class.id?
      def id_generator = self.class.__send__(:id_generator)
      def require_id! = self.class.__send__(:require_id!)
    end
  end
end
