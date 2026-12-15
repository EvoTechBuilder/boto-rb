# frozen_string_literal: true

module Boto
  module CoreExt
    # Time.zone: o fuso da aplicação, ou o da fiber dentro de Boto::TimeZone.use.
    module TimeZone
      NATIVE_OWNER = "a native extension"

      def zone = Boto::TimeZone.current

      # Só o Boto define Time.zone no processo: outra definição levanta ConflictError.
      def self.install(target = ::Time)
        return if target.singleton_class.include?(self)

        check_conflict!(target)
        target.singleton_class.prepend(self)
      end

      def self.check_conflict!(target)
        return unless target.respond_to?(:zone)

        raise Boto::TimeZone::ConflictError, conflict_message(target.method(:zone).source_location)
      end

      def self.conflict_message(location)
        owner = location ? location.join(":") : NATIVE_OWNER
        "Time.zone is already defined by #{owner}; boto-rb needs Time.zone for itself"
      end

      private_class_method :check_conflict!, :conflict_message
    end
  end
end
