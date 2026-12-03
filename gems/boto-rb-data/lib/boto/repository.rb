# frozen_string_literal: true

module Boto
  # Read access to one table, with rows mapped to an entity: a Data, or a Boto::Model. Repositories are classes,
  # each one a direct subclass of Boto::Repository, because the boot check finds them through Class#subclasses.
  class Repository
    extend Reading
    extend Writing
    extend ModelWriting

    DEFAULT_CLOCK = -> { Time.now }

    class << self
      # Replaced in tests, so timestamps can be checked without waiting on the real time.
      attr_writer :clock, :id_generator

      def clock = @clock || DEFAULT_CLOCK

      # The class given to entity, nil until declared.
      def entity_class = @entity_class

      # Binds at once, so the finders exist at boot. A model that compiles later is bound again by prepare!.
      def entity(entity_class)
        @entity_class = entity_class
        bind!
      end

      def table(name)
        @table = name
      end

      def declared?
        !@entity_class.nil? && !@table.nil?
      end

      # Called by the :database plugin on every model of the project before any check: the id and timestamps
      # come from the table, so the table columns are read first for all models, then they compile.
      def infer_shape!(database)
        Mapping::ModelShape.infer!(@entity_class, table_name, database) if model_entity?
      end

      # Compiles the model, then binds again: the columns and the finders depend on its shape.
      def prepare!
        return unless model_entity?

        @entity_class.compile!
        bind!
      end

      # Data entities always have an id; a model has one unless it declares id false.
      def id?
        !mapper.model? || mapper.entity.id?
      end

      # Raises on the first problem between the entity and the table: a missing column, or a model type the column
      # cannot hold.
      def check!(db)
        raise SchemaMismatch, "#{name}: table #{table_name} does not exist" unless db.table_exists?(table_name)

        error = mapper.schema_errors(table_name, db.schema(table_name).to_h).first
        raise SchemaMismatch, "#{name}: #{error}" if error
      end

      private

      def mapper_for(entity_class)
        return Mapping::ModelMapper.new(entity_class) if entity_class < Boto::Model

        Boto::Database::EntityMapper.new(entity_class)
      end

      def define_finder(member)
        name = :"find_by_#{member}"
        define_singleton_method(name) { |value, includes: nil| find_by(member, value, includes:) }
        name
      end

      def mapper
        @mapper || bind!
      end

      # Builds the mapper and the finders from the entity as it is now. A finder of a member that went away is removed.
      def bind!
        raise MissingDeclarationError, "#{name} has no entity; declare it with `entity YourData`" if @entity_class.nil?

        @mapper = mapper_for(@entity_class)
        @finder_names&.each { singleton_class.remove_method(_1) }
        @finder_names = @mapper.members.map { define_finder(_1) }
        @mapper
      end

      def model_entity? = @entity_class < Boto::Model

      def table_name
        @table || raise(MissingDeclarationError, "#{name} has no table; declare it with `table :name`")
      end

      def dataset
        database[table_name]
      end

      # By-id calls on a model without id: the row has no id to look it up by.
      def require_id!
        return if id?

        raise MissingIdError, "#{name} has no id: use where(...) or delete_where(...)"
      end

      # Read from the database, not the entity: these names never come from a request.
      def primary_key_columns
        database.schema(table_name).filter_map { |column, info| column if info[:primary_key] }
      end

      # Asked on every call, never memorized: a reload replaces the connection.
      def database
        Boto::Database::Connections.for(namespace)
      end

      # The project owning the class is the first segment of its name (Catalogo::ProductRepository -> Catalogo).
      def namespace
        @namespace ||= Object.const_get(name.split("::").first)
      end
    end
  end
end
