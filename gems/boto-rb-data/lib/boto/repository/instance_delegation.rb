# frozen_string_literal: true

module Boto
  class Repository
    # Class side of the instance methods. Each repository class has one frozen instance, made on first use, and
    # every delegator forwards with `...`, so a call through the class allocates nothing beyond the method itself.
    module InstanceDelegation
      # A user method with one of these names would replace the repository's own method, inside it and on the class.
      RESERVED_NAMES = (
        ClassState.private_instance_methods(false) +
        Reading.public_instance_methods(false) +
        Writing.public_instance_methods(false) +
        BulkWriting.public_instance_methods(false) +
        BulkUpdating.public_instance_methods(false) +
        Upserting.public_instance_methods(false)
      ).freeze

      # Runs for every def in a repository subclass; the class method is set up only for public methods.
      def method_added(name)
        super
        return unless public_method_defined?(name)

        refuse_reserved!(name)
        delegate_to_instance(name)
      end

      private

      def refuse_reserved!(name)
        return unless RESERVED_NAMES.include?(name)

        raise ArgumentError, "#{self}##{name} clashes with the repository's own #{name}: rename the method"
      end

      def delegate_modules(*modules)
        modules.each { |mod| mod.public_instance_methods(false).each { delegate_to_instance(it) } }
      end

      # Defined at boot, with the method's name, so the request path only calls the generated method.
      def delegate_to_instance(name)
        singleton_class.class_eval(<<~RUBY, __FILE__, __LINE__ + 1)
          def #{name}(...) = shared_instance.#{name}(...)
        RUBY
      end

      def shared_instance = @shared_instance ||= new.freeze
    end
  end
end
