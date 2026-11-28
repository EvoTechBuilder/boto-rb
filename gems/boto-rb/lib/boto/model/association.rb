# frozen_string_literal: true

module Boto
  class Model
    # A relationship declared with belongs_to or has_many. The target class is looked up only once the
    # project is loaded, so resolve returns a copy with the target filled in.
    class Association < Data.define(:kind, :name, :model_name, :key, :required, :target)
      KINDS = %i[belongs_to has_many].freeze
      ID_SUFFIX = "_id"
      # Stands for a relationship nobody passed, so its reader can tell it from a loaded nil.
      UNLOADED = Object.new.freeze

      def self.build(kind, name, model:, key:, required:, declared:)
        FieldDeclaration.validate_name!(name, declared)
        validate_option!(:model, model, String)
        validate_option!(:key, key, Symbol)
        symbol = name.to_sym
        foreign_key = key || (:"#{symbol}#{ID_SUFFIX}" if kind == :belongs_to)
        new(kind:, name: symbol, model_name: model, key: foreign_key, required:, target: nil)
      end

      def self.read(value, name)
        raise NotLoadedError, "#{name} is not loaded; pass includes: :#{name}" if value.equal?(UNLOADED)

        value
      end

      def self.validate_option!(option, value, type)
        return if value.nil? || value.is_a?(type)

        raise ArgumentError, "#{option} must be a #{type}"
      end

      private_class_method :validate_option!

      def belongs_to? = kind == :belongs_to

      def collection? = kind == :has_many

      def ivar_name = "@__boto_association_#{name}"

      def resolve(owner)
        path = model_name || default_path(owner)
        target = find_target(owner, path)
        check_id!(owner, belongs_to? ? target : owner)
        resolved_key = key || inverse_key(owner)
        check_inverse!(owner, target, resolved_key) if collection?
        with(model_name: path, key: resolved_key, target:)
      end

      private

      def default_path(owner)
        short = Naming.camelize(collection? ? Naming.singular(name) : name)
        [owner.name.to_s.rpartition("::").first, short].reject(&:empty?).join("::")
      end

      # The foreign key lives on the target, named after the owner: Category has_many products -> category_id.
      def inverse_key(owner)
        short = owner.name.to_s.rpartition("::").last
        raise ArgumentError, "#{owner} needs a name to resolve has_many :#{name}" if short.empty?

        :"#{Naming.underscore(short)}#{ID_SUFFIX}"
      end

      def find_target(owner, path)
        raise ArgumentError, "#{owner}.#{name}: model #{path} not found" unless Object.const_defined?(path, false)

        target = Object.const_get(path, false)
        return target if target.is_a?(Class) && target < Model

        raise ArgumentError, "#{owner}.#{name}: #{path} is not a Boto::Model"
      end

      # A foreign key points at an id: the target's for belongs_to, the owner's for has_many.
      def check_id!(owner, referenced)
        return if referenced.id?

        raise ArgumentError, "#{owner}.#{name}: model #{referenced} has no id"
      end

      def check_inverse!(owner, target, foreign_key)
        return if target.associations.any? { _1.belongs_to? && _1.key == foreign_key }

        raise ArgumentError, "#{owner}.#{name}: #{target} has no belongs_to with key #{foreign_key}"
      end
    end
  end
end
