# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

# The happy path: every declaration here resolves, so the boot can resolve the whole namespace at once.
module AccessorsShop
  class CardRepository < Boto::Repository; end
  class BoardRepository < Boto::Repository; end

  module Archive
    class CardRepository < Boto::Repository; end
  end

  module Cards
    class Move < Boto::Operation
      repository :card_repository
      repositories :board_repository
      repository :archived_cards, Archive::CardRepository

      def call = [card_repository, board_repository, archived_cards]
    end
  end

  class Show < Boto::Endpoint
    get "/boards/:id"
    repository :board_repository

    def call(**) = board_repository
  end

  class Guard < Boto::Middleware
    repository :card_repository
  end

  # A plain class, with no params DSL: a host registered by another gem.
  class Report; end
end

# A registered host and its subclass, both with declarations that stay pending.
module AccessorsFamily
  class CardRepository < Boto::Repository; end

  class Base < Boto::Operation
    repository :card_repository
  end

  class Child < Base
    repository :card_store, CardRepository
  end
end

module AccessorsOther
  class Repo < Boto::Repository; end
end

# Declarations that only fail on resolution. They stay pending after a failure, so the boot keeps refusing.
module AccessorsBad
  class Ghost < Boto::Operation
    repository :ghost_repository
  end

  class Plain; end

  class NotARepository < Boto::Operation
    repository :plain, Plain
  end

  class Thief < Boto::Operation
    repository :stolen, AccessorsOther::Repo
  end
end

# A namespace whose classes are only resolved on first use, never by a boot.
module AccessorsLazy
  class BoardRepository < Boto::Repository; end

  class Ping < Boto::Operation
    repository :board_repository

    def call = board_repository
  end
end

class AccessorsTest < Minitest::Test
  ALLOCATION_CALLS = 10_000
  WARM_UP_ROUNDS = 3
  MEASUREMENT_CEILING = 4

  def test_singular_declaration_returns_the_repository_of_the_project
    instance = AccessorsShop::Cards::Move.send(:new)

    assert_same AccessorsShop::CardRepository, instance.send(:card_repository)
  end

  def test_plural_declaration_names_each_repository
    AccessorsShop::Cards::Move.resolve_all_repositories!
    instance = AccessorsShop::Cards::Move.send(:new)

    assert_same AccessorsShop::BoardRepository, instance.send(:board_repository)
  end

  def test_explicit_form_accepts_any_repository_of_the_project_in_a_subfolder
    AccessorsShop::Cards::Move.resolve_all_repositories!
    instance = AccessorsShop::Cards::Move.send(:new)

    assert_same AccessorsShop::Archive::CardRepository, instance.send(:archived_cards)
  end

  def test_declared_methods_are_private
    instance = AccessorsShop::Cards::Move.send(:new)

    assert_includes instance.private_methods, :card_repository
    refute_includes instance.public_methods, :card_repository
  end

  def test_endpoints_and_middlewares_take_the_declarations
    AccessorsShop::Show.resolve_all_repositories!
    AccessorsShop::Guard.resolve_all_repositories!

    assert_same AccessorsShop::BoardRepository, AccessorsShop::Show.new.call(id: 1)
    assert_same AccessorsShop::CardRepository, AccessorsShop::Guard.new(nil).send(:card_repository)
  end

  def test_the_boot_resolves_every_class_of_the_namespace
    Boto::Repository::Accessors.resolve_all!(AccessorsShop)

    assert_empty AccessorsShop::Cards::Move.repository_declarations
    assert_empty AccessorsShop::Show.repository_declarations
    assert_empty AccessorsShop::Guard.repository_declarations
  end

  def test_the_first_call_resolves_without_an_app
    instance = AccessorsLazy::Ping.send(:new)

    assert_includes AccessorsLazy::Ping.repository_declarations, :board_repository
    assert_same AccessorsLazy::BoardRepository, instance.send(:board_repository)
    assert_empty AccessorsLazy::Ping.repository_declarations
  end

  def test_an_unknown_name_stops_the_boot_with_the_constant_searched
    error = assert_raises(Boto::Repository::UnknownRepository) do
      AccessorsBad::Ghost.resolve_repository!(:ghost_repository)
    end

    assert_equal "AccessorsBad::Ghost: repository ghost_repository resolves to AccessorsBad::GhostRepository, " \
                 "which is not a Boto::Repository of the project", error.message
  end

  def test_an_explicit_class_that_is_not_a_repository_is_unknown
    assert_raises(Boto::Repository::UnknownRepository) do
      AccessorsBad::NotARepository.resolve_repository!(:plain)
    end
  end

  def test_an_explicit_repository_of_another_project_is_unknown
    assert_raises(Boto::Repository::UnknownRepository) do
      AccessorsBad::Thief.resolve_repository!(:stolen)
    end
  end

  def test_a_failed_resolution_keeps_the_declaration_pending
    assert_raises(Boto::Repository::UnknownRepository) { AccessorsBad::Ghost.resolve_repository!(:ghost_repository) }

    assert_includes AccessorsBad::Ghost.repository_declarations, :ghost_repository
  end

  def test_a_name_that_is_already_a_method_conflicts
    error = assert_raises(Boto::Repository::NameConflict) do
      Class.new(Boto::Operation) { repository :call }
    end

    assert_match(/repository call is already a method or a param/, error.message)
  end

  def test_a_name_declared_twice_conflicts
    assert_raises(Boto::Repository::NameConflict) do
      Class.new(Boto::Operation) do
        repository :card_repository
        repositories :card_repository
      end
    end
  end

  def test_a_param_of_the_endpoint_with_the_same_name_conflicts_on_resolution
    endpoint = Class.new(Boto::Endpoint) do
      param :board_repository, Integer
      repository :board_repository
    end

    assert_raises(Boto::Repository::NameConflict) { endpoint.resolve_repository!(:board_repository) }
  end

  def test_the_plugin_refuses_to_start_on_an_unknown_repository
    dir = Dir.mktmpdir("accessors-plugin")
    FileUtils.mkdir_p(File.join(dir, "config"))
    File.write(File.join(dir, "config", "database.yml"), "test:\n  url: \"sqlite::memory:\"\n")
    plugin = Boto::Plugins::Database.new(env_name: "test", env: {}, project_dir: dir)
    plugin.attach(Struct.new(:title).new("AccessorsBad"))

    assert_raises(Boto::Repository::UnknownRepository) { plugin.start }
    refute Boto::Database::Connections.registered?(AccessorsBad)
  ensure
    FileUtils.remove_entry(dir) if dir
  end

  # One object per call would be ALLOCATION_CALLS objects; the ceiling only covers the measurement itself (GC.stat).
  def test_calling_the_accessor_allocates_nothing
    instance = AccessorsShop::Cards::Move.send(:new)
    WARM_UP_ROUNDS.times { ALLOCATION_CALLS.times { instance.send(:card_repository) } }

    allocated = allocated_by { ALLOCATION_CALLS.times { instance.send(:card_repository) } }

    assert_operator allocated, :<=, MEASUREMENT_CEILING
  end

  def test_the_core_hosts_are_registered_and_the_list_is_frozen
    assert_equal [Boto::Operation, Boto::Endpoint, Boto::Middleware], Boto::Repository::Accessors.hosts.first(3)
    assert_predicate Boto::Repository::Accessors.hosts, :frozen?
  end

  def test_a_registered_class_gets_the_macro_and_resolves_on_boot
    with_registered_hosts do
      Boto::Repository::Accessors.register(AccessorsShop::Report)
      AccessorsShop::Report.repository :card_repository
      Boto::Repository::Accessors.resolve_all!(AccessorsShop)

      assert_empty AccessorsShop::Report.repository_declarations
      assert_same AccessorsShop::CardRepository, AccessorsShop::Report.new.send(:card_repository)
    end
  end

  def test_registering_twice_does_not_duplicate
    with_registered_hosts do
      Boto::Repository::Accessors.register(AccessorsShop::Report)
      Boto::Repository::Accessors.register(AccessorsShop::Report)

      assert_equal 1, Boto::Repository::Accessors.hosts.count(AccessorsShop::Report)
    end
  end

  def test_a_host_below_another_host_does_not_repeat_its_owners
    with_registered_hosts do
      Boto::Repository::Accessors.register(AccessorsFamily::Base)
      owners = Boto::Repository::Accessors.owners_of(AccessorsFamily)

      assert_equal [AccessorsFamily::Base, AccessorsFamily::Child], owners.sort_by(&:name)
    end
  end

  private

  # Restores the host list, so a registration never leaks into the other tests.
  def with_registered_hosts
    saved = Boto::Repository::Accessors.hosts
    yield
  ensure
    Boto::Repository::Accessors.instance_variable_set(:@hosts, saved)
  end

  def allocated_by
    before = GC.stat(:total_allocated_objects)
    yield
    GC.stat(:total_allocated_objects) - before
  end
end
