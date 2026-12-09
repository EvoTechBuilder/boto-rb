# frozen_string_literal: true

require "fileutils"

# The shop fixture as a project with a src/ folder: its endpoints, schemas and views live under src/.
module ShopLayout
  DIR = File.expand_path("shop", __dir__)
  TMP = File.join(DIR, "tmp")
  PROJECT = Boto::Project.new(name: "shop", template: :webapi, refs: [], line: 1)
  LAYOUT = Boto::ProjectLayout.new(PROJECT, dir: DIR)
end

# The stylesheet of each boot is written under the fixture's tmp folder; it is removed once the run ends.
Minitest.after_run { FileUtils.rm_rf(ShopLayout::TMP) }
