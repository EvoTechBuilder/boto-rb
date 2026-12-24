# frozen_string_literal: true

module Boto
  class Repository
    # `repository :card_repository`, `repositories :card_repository, :board_repository` and the explicit
    # `repository :cards, Tasks::CardRepository` at the top of an operation, endpoint or middleware. Each name becomes
    # a private method. The constant is looked up once (at the :database start, or at the first call without an app)
    # and the method is then redefined to return it, so a later call allocates nothing.
    module Accessors
      NAMESPACE_SEPARATOR = "::"
      # Replaced on each register, never changed: a list read earlier stays the same.
      @hosts = [].freeze
      UNKNOWN_MESSAGE = "%<owner>s: repository %<name>s resolves to %<constant>s, " \
                        "which is not a Boto::Repository of the project"
      CONFLICT_MESSAGE = "%<owner>s: repository %<name>s is already a method or a param of the class"

      def repository(name, klass = nil) = declare_repository(name, klass)

      def repositories(*names) = names.each { declare_repository(it, nil) }

      # Pending names: name => the explicit class, or nil to find the class by name.
      def repository_declarations
        @repository_declarations ||= {}
      end

      def resolve_all_repositories!
        repository_declarations.keys.each { resolve_repository!(it) }
      end

      # Public because the method declared at class level calls it on its owner.
      def resolve_repository!(name)
        ensure_no_param!(name)
        value = Accessors.lookup(self, name, repository_declarations.fetch(name))
        repository_declarations.delete(name)
        define_resolved_repository(name, value)
        value
      end

      # Gems extend the classes that take the declarations here. Registering twice changes nothing.
      def self.register(host)
        @hosts = (@hosts | [host]).freeze
        host.extend(self)
      end

      def self.hosts = @hosts

      # Called by the :database plugin at start, for the classes of its project.
      def self.resolve_all!(project)
        owners_of(project).each(&:resolve_all_repositories!)
      end

      # A host can be a subclass of another host, so the same owner shows up once per host it descends from.
      def self.owners_of(project)
        prefix = "#{project.name}#{NAMESPACE_SEPARATOR}"
        hosts.flat_map { [it, *descendants(it)] }.uniq.select do |owner|
          owner.name.to_s.start_with?(prefix) && owner.repository_declarations.any?
        end
      end

      def self.descendants(klass) = klass.subclasses.flat_map { [it, *descendants(it)] }

      # The project is the first segment of the owner's name, as in ProjectApp and Repository.namespace.
      def self.lookup(owner, name, klass)
        project = Object.const_get(owner.name.split(NAMESPACE_SEPARATOR).first, false)
        target = klass || named_constant(project, name)
        return target if repository_of?(target, project)

        raise UnknownRepository, format(UNKNOWN_MESSAGE, owner: owner, name: name,
                                                         constant: constant_name(project, name, klass))
      end

      def self.named_constant(project, name)
        short = camelize(name)
        project.const_get(short, false) if project.const_defined?(short, false)
      end

      def self.repository_of?(target, project)
        target.is_a?(Class) && target < Boto::Repository &&
          target.name.to_s.start_with?("#{project.name}#{NAMESPACE_SEPARATOR}")
      end

      def self.constant_name(project, name, klass)
        klass ? klass.to_s : [project.name, camelize(name)].join(NAMESPACE_SEPARATOR)
      end

      # The project loader uses Zeitwerk's default inflector, so the name maps to the constant of its file.
      def self.camelize(name) = Zeitwerk::Inflector.new.camelize(name.to_s, nil)

      private

      def declare_repository(name, klass)
        ensure_free_name!(name)
        repository_declarations[name] = klass
        owner = self
        define_method(name) { owner.resolve_repository!(name) }
        private name
      end

      def define_resolved_repository(name, value)
        remove_method(name)
        define_method(name) { value }
        private name
      end

      def ensure_free_name!(name)
        return unless method_defined?(name) || private_method_defined?(name)

        raise NameConflict, format(CONFLICT_MESSAGE, owner: self, name: name)
      end

      def ensure_no_param!(name)
        return unless respond_to?(:params) && params.names.include?(name)

        raise NameConflict, format(CONFLICT_MESSAGE, owner: self, name: name)
      end
    end
  end
end
