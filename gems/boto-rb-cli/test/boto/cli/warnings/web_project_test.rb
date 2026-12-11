# frozen_string_literal: true

require "test_helper"
require "boto/web"
require "support/web_warnings_helpers"

class Boto::CLI::Warnings::WebProjectTest < Minitest::Test
  include WebWarningsHelpers

  VIEW = "class Painel::Views::Home::Index < Boto::View\nend\n"
  ENDPOINT = "class Painel::Home::Index < Boto::Endpoint\nend\n"
  KIT = Boto::Web::UI::Kit.new(name: :fakekit, prefix: nil, root: "/kits/fake", gem_name: "boto-ui-fake")
  PREFIXED_KIT = KIT.with(prefix: "fk")

  # A kit's component, as UI.load mounts it: the constants under Boto::UI::<Name>::Components.
  module ::Boto
    module UI
      module Fakekit
        module Components
          class Card < Boto::Component
            selector "card"
          end
        end
      end
    end
  end

  # The project's own components, under the namespace the boot loads.
  module KitPainel
    module Components
      class Card < Boto::Component
        selector "card"
      end
    end
  end

  def test_the_kits_of_the_project_are_listed_in_one_line
    warnings = with_project({}, kits: [PREFIXED_KIT]) { |web| web.warnings }

    assert_equal ["#{PROJECT}: ui kits: fakekit (boto-ui-fake, prefix fk)"], warnings
  end

  def test_a_kit_with_the_same_selector_as_a_project_component_fails
    failures = failures_for(namespace: KitPainel, kits: [KIT])

    assert_equal 1, failures.size
    assert_includes failures.first, "selector \"card\" is declared twice"
    assert_includes failures.first, "KitPainel::Components::Card"
    assert_includes failures.first, "Boto::UI::Fakekit::Components::Card"
    assert_includes failures.first, "gem boto-ui-fake"
  end

  # No template in the kit folder: the missing one is looked up there, not next to the component's source.
  def test_a_kit_component_looks_for_its_template_in_the_kit_folder
    Dir.mktmpdir do |root|
      warnings = with_project({}, namespace: KitPainel, kits: [KIT.with(prefix: "kt", root:)]) { |web| web.warnings }

      folder = File.join(root, "src/views/_components")
      assert(warnings.any? { _1.include?(folder) && _1.include?("could not be checked") })
    end
  end

  def test_a_prefixed_kit_does_not_collide_with_the_project_selector
    assert_empty failures_for(namespace: KitPainel, kits: [PREFIXED_KIT])
  end

  def test_the_view_warnings_run_without_the_loaded_code
    warnings = warnings_for("views/home/index.rb" => VIEW, "endpoints/home/index.rb" => ENDPOINT)

    assert_equal 1, warnings.size
    assert_includes warnings.first, "endpoints/home/index.rb has no route, but views/home/index.rb renders it"
  end

  def test_a_project_with_a_clean_view_has_no_warning
    files = { "views/home/index.rb" => VIEW,
              "endpoints/home/index.rb" => "class Painel::Home::Index < Boto::Endpoint\n  get \"/\"\nend\n" }

    assert_empty warnings_for(files)
  end

  private

  def warnings_for(files)
    with_project(files) { |web| web.warnings }
  end

  def failures_for(namespace:, kits:)
    with_project({}, namespace:, kits:) { |web| web.failures }
  end

  def with_project(files, namespace: nil, kits: [])
    with_web_project(files) do |_layout, dir|
      project = Boto::Project.new(name: PROJECT, template: :web, refs: [], line: 1, paths: {})
      yield Boto::CLI::Warnings::WebProject.new(project: project, dir: dir, configuration: nil, namespace:, kits:)
    end
  end
end
