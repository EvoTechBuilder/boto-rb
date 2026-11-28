# frozen_string_literal: true

module Boto
  # Base class of the data models. Fields are declared like a Boto::Schema, but the model is strict:
  # it checks values and never converts them.
  class Model
    # Raised with every problem of a declaration or of a value, so one attempt reports them all.
    class Invalid < ArgumentError
      SEPARATOR = "; "

      attr_reader :errors

      def initialize(errors)
        @errors = errors.freeze
        super(errors.map { |error| "#{error[:field]} #{error[:message]}" }.join(SEPARATOR))
      end
    end

    # Raised when a relationship is read without being loaded. Used by the relationships task.
    class NotLoadedError < StandardError; end

    include Value

    def self.inherited(subclass)
      super
      return if self == Boto::Model

      raise ArgumentError, "#{subclass} cannot inherit from #{self}; models inherit from Boto::Model"
    end

    def self.field(name, type, required: true, **options)
      raise FrozenError, "#{self} is already compiled" if compiled?

      field_definitions << FieldDeclaration.build(name, type, required:, existing: field_definitions, **options)
      name
    end

    def self.timestamps(enabled)
      raise FrozenError, "#{self} is already compiled" if compiled?
      raise ArgumentError, "timestamps must be true or false" unless [true, false].include?(enabled)

      @timestamps = enabled
    end

    def self.timestamps? = @timestamps != false

    def self.field_definitions = @field_definitions ||= []

    def self.field_names = @field_names

    def self.compiled? = @compiled == true

    def self.new(**attrs)
      compile!
      super
    end

    # Implicit fields join the declared ones here, so field_definitions lists them only once compiled.
    def self.compile!(ids: :integer)
      return self if compiled?

      @field_definitions = ImplicitFields.build(declared: field_definitions, ids:, timestamps: timestamps?).freeze
      @field_names = field_definitions.map(&:name).freeze
      Compiler.new(self).compile
      @compiled = true
      self
    end
  end
end
