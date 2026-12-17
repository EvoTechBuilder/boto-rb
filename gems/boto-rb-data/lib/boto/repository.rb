# frozen_string_literal: true

module Boto
  # Read access to one table, with rows mapped to an entity: a Data, or a Boto::Model. Repositories are classes,
  # each one a direct subclass of Boto::Repository, because the boot check finds them through Class#subclasses.
  # Their methods are written as instance methods; the class calls them through one shared frozen instance.
  class Repository
    include Reading
    include Writing
    include ModelWriting
    include BulkWriting
    include BulkUpdating
    include Upserting
    include ClassState
    extend InstanceDelegation

    delegate_modules Reading, Writing, ModelWriting, BulkWriting, BulkUpdating, Upserting
    private_class_method :query

    DEFAULT_CLOCK = -> { Time.now }

    class << self
      # Replaced in tests, so timestamps can be checked without waiting on the real time.
      attr_writer :clock, :id_generator, :max_binds

      def clock = @clock || DEFAULT_CLOCK

      # The bind limit of the bulk writes: the dialect's, unless a test sets a smaller one.
      def max_binds = @max_binds || statements.dialect.max_binds

      # The class given to entity, nil until declared.
      attr_reader :entity_class

      # Binds at once, so the finders exist at boot. A model that compiles later is bound again by prepare!.
      def entity(entity_class)
        @entity_class = entity_class
        bind!
      end

      def table(name)
        @table = name
      end

      # What a query that joins this repository reads from it (its table, members and decoders).
      def join_target
        JoinTarget.new(table: table_name, mapper: mapper, reader: reader.value_reader)
      end

      def declared?
        !@entity_class.nil? && !@table.nil?
      end

      # Called by the :database plugin on every model of the project before any check: the id and timestamps
      # come from the table, so the table columns are read first for all models, then they compile.
      def infer_shape!(database)
        Mapping::ModelShape.infer!(@entity_class, table_name, database) if model_entity?
      end

      # Compiles the model, binds again (the columns and the finders depend on its shape), then compiles the
      # statements against the database the boot connected.
      def prepare!(database)
        @entity_class.compile! if model_entity?
        columns = database.schema.columns(table_name)
        bind!(trusted_reads(columns, database.dialect))
        @statements = Statements.new(name: name, table: table_name, dialect: database.dialect, mapper: mapper,
                                     columns: columns, id: id?)
      end

      # Data entities always have an id; a model has one unless it declares id false.
      def id?
        !mapper.model? || mapper.entity.id?
      end

      # Raises on the first problem between the entity and the table: a missing column, or a model type the column
      # cannot hold.
      def check!(db)
        columns = db.schema.columns(table_name)
        raise SchemaMismatch, "#{name}: table #{table_name} does not exist" if columns.empty?

        error = mapper.schema_errors(table_name, columns.to_h { [it.name, it] }).first
        raise SchemaMismatch, "#{name}: #{error}" if error
      end

      private

      # Injected through id_generator=, so a test can fix the ids; the default follows the project's ids.
      def id_generator = @id_generator || Mapping::IdGenerator.for(mapper.entity.compile!.ids)

      # Asked on every call, never memorized: a reload replaces the connection.
      def database
        Boto::Database::Connections.for(namespace)
      end

      def mapper
        @mapper || bind!
      end

      def reader = statements.reader

      # By-id calls on a model without id: the row has no id to look it up by.
      def require_id!
        return if id?

        raise MissingIdError, "#{name} has no id: use where(...) or delete_where(...)"
      end

      # A repository without a table reports the missing declaration, the clearer error, before the unprepared one.
      def statements
        return @statements if @statements

        table_name
        raise MissingDeclarationError, "#{name} is not prepared: call prepare! with its database first"
      end

      def mapper_for(entity_class, trusted)
        return Mapping::ModelMapper.new(entity_class, trusted) if entity_class < Boto::Model

        Boto::Database::EntityMapper.new(entity_class)
      end

      # The fields a read can skip, from the table's columns and what the dialect enforces. Data entities have none.
      def trusted_reads(columns, dialect)
        return [] unless model_entity?

        Mapping::ReadChecks.trusted(@entity_class, columns.to_h { [it.name, it] }, dialect.enforces)
      end

      def define_finder(member)
        name = :"find_by_#{member}"
        define_singleton_method(name) { |value, includes: nil| shared_instance.find_by(member, value, includes:) }
        name
      end

      # Builds the mapper and the finders from the entity as it is now. A finder of a member that went away is removed.
      def bind!(trusted = [])
        raise MissingDeclarationError, "#{name} has no entity; declare it with `entity YourData`" if @entity_class.nil?

        @mapper = mapper_for(@entity_class, trusted)
        @finder_names&.each { singleton_class.remove_method(it) }
        @finder_names = @mapper.members.map { define_finder(it) }
        @mapper
      end

      def model_entity? = @entity_class < Boto::Model

      def table_name
        @table || raise(MissingDeclarationError, "#{name} has no table; declare it with `table :name`")
      end

      # The project owning the class is the first segment of its name (Catalogo::ProductRepository -> Catalogo).
      def namespace
        @namespace ||= Object.const_get(name.split("::").first)
      end
    end
  end
end
