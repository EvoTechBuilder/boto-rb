# frozen_string_literal: true

require "fileutils"

# The fixture app as a project: flat, so its views, assets and tmp sit at its root.
module WebAppLayout
  DIR = File.expand_path("app", __dir__)
  TMP = File.join(DIR, "tmp")
  PROJECT = Boto::Project.new(name: "web_app", template: :webapi, refs: [], line: 1)
  LAYOUT = Boto::ProjectLayout.new(PROJECT, dir: DIR)
end

# The stylesheet of each boot is written under the fixture's tmp folder; it is removed once the run ends.
Minitest.after_run { FileUtils.rm_rf(WebAppLayout::TMP) }
