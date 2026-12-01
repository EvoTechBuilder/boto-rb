# frozen_string_literal: true

module Boto
  module Database
    # Raised when a project asks for its database but neither config/database.yml nor its plugins enable :database.
    class MissingDatabaseError < StandardError
      def initialize(namespace)
        super("#{namespace} has no database: create config/database.yml, or add plugin.use :database to its config/plugins.rb")
      end
    end
  end
end
