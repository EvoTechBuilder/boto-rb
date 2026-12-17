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

    # Raised when a relationship is read without being loaded: pass it to new, or load it with includes:.
    class NotLoadedError < StandardError; end

    include Value

    NO_ASSOCIATIONS = [].freeze
    NO_RELATIONS = {}.freeze
    DEFAULT_IDS = :integer
    CUSTOM_INITIALIZE_MESSAGE = "is redefined: restore skips its code, so validate through the model DSL " \
                                "(field, belongs_to, has_many)"

    def self.inherited(subclass)
      super
      return if self == Boto::Model

      raise ArgumentError, "#{subclass} cannot inherit from #{self}; models inherit from Boto::Model"
    end

    def self.field(name, type, required: true, **)
      raise FrozenError, "#{self} is already compiled" if compiled?

      field_definitions << FieldDeclaration.build(name, type, required:, existing: field_definitions, **)
      name
    end

    def self.belongs_to(name, model: nil, key: nil, required: true)
      declare_association(:belongs_to, name, model:, key:, required:)
    end

    def self.has_many(name, model: nil, key: nil)
      declare_association(:has_many, name, model:, key:, required: false)
    end

    def self.timestamps(enabled)
      raise FrozenError, "#{self} is already compiled" if compiled?
      raise ArgumentError, "timestamps must be true or false" unless [true, false].include?(enabled)

      @timestamps = enabled
      @timestamps_declared = true
    end

    def self.timestamps? = @timestamps != false

    # Only false is accepted: the id is always there unless the model drops it on purpose.
    def self.id(value)
      raise FrozenError, "#{self} is already compiled" if compiled?
      raise ArgumentError, "id must be false" unless value == false

      @id_enabled = false
      @id_declared = true
    end

    def self.id? = @id_enabled != false

    # Fills in only what the model left undeclared. The Repository calls it with the table's columns, before compile!.
    def self.infer_shape!(id:, timestamps:)
      raise FrozenError, "#{self} is already compiled" if compiled?

      @id_enabled = id unless @id_declared
      @timestamps = timestamps unless @timestamps_declared
    end

    # Stores the ids type now, so the boot can prepare every model before the tables are read.
    def self.prepare!(ids:)
      raise FrozenError, "#{self} is already compiled" if compiled?

      @prepared_ids = ids
    end

    def self.field_definitions = @field_definitions ||= []

    class << self
      attr_reader :field_names
    end

    class << self
      attr_reader :input_names
    end

    def self.associations = @associations || NO_ASSOCIATIONS

    def self.compiled? = @compiled == true

    # The id type the project compiled with (:integer, :uuid_v7 or :uuid_v4), nil before compile!.
    class << self
      attr_reader :ids
    end

    def self.new(**attrs)
      compile!
      super
    end

    # Compiles on first use, as new does; the compiled class then answers with its own generated restore.
    def self.restore(values, relations = nil)
      compile!.restore(values, relations)
    end

    # Implicit fields join the declared ones here, so field_definitions lists them only once compiled.
    # Relationships resolve here too: the classes must be loaded, which the Boot guarantees after eager load.
    def self.compile!(ids: prepared_ids)
      return self if compiled?

      reject_custom_initialize!
      resolved = Associations.resolve(self, associations)
      definitions = ImplicitFields.build(declared: declared_definitions(resolved, ids), ids:, timestamps: timestamps?,
                                         id: id?)
      Associations.check_names!(resolved, definitions.map(&:name))
      install(definitions, resolved)
      @ids = ids
      Compiler.new(self).compile
      @compiled = true
      self
    end

    def self.declare_association(kind, name, model:, key:, required:)
      raise FrozenError, "#{self} is already compiled" if compiled?

      declared = field_definitions + associations
      @associations = associations + [Association.build(kind, name, model:, key:, required:, declared:)]
      name
    end

    def self.declared_definitions(resolved, ids)
      field_definitions + Associations.foreign_key_definitions(resolved, ids:, existing: field_definitions)
    end

    def self.install(definitions, resolved)
      @associations = resolved
      @field_definitions = definitions.freeze
      @field_names = definitions.map(&:name).freeze
      @input_names = (@field_names + resolved.map(&:name)).to_set.freeze
    end

    # Compiler defines its own initialize, so only one that is not BasicObject's was written by the model.
    def self.reject_custom_initialize!
      return if instance_method(:initialize).owner == BasicObject

      raise Invalid, [{ field: :initialize, message: CUSTOM_INITIALIZE_MESSAGE }]
    end

    def self.prepared_ids = @prepared_ids || DEFAULT_IDS

    private_class_method :declare_association, :declared_definitions, :install, :reject_custom_initialize!,
                         :prepared_ids
  end
end
