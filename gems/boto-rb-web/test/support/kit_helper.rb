# frozen_string_literal: true

# The test kit of the gem (test/support/kits/boto-ui-testkit): mounts its components and builds its Kit.
module KitHelper
  TESTKIT_UI = File.expand_path("kits/boto-ui-testkit/lib/boto/ui/testkit/ui.rb", __dir__)
  TESTKIT_ROOT = File.dirname(File.realpath(TESTKIT_UI))

  def mount_testkit = Boto::Web::UI.load(find_files: ->(_pattern) { [TESTKIT_UI] })

  def testkit_kit(gem_name: "boto-ui-testkit")
    Boto::Web::UI::Kit.new(name: :testkit, prefix: "tk", root: TESTKIT_ROOT, gem_name:)
  end
end
