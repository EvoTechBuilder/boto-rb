# frozen_string_literal: true

# site.boto_version: the version the pages show, taken from the release tag (v0.33.1 -> 0.33.1). The docs
# workflow passes the pushed tag in BOTO_DOCS_TAG; a local build uses the latest tag of the repository.
Jekyll::Hooks.register :site, :after_init do |site|
  tag = ENV["BOTO_DOCS_TAG"].to_s
  tag = `git tag --list 'v*' --sort=-v:refname`.lines.first.to_s.strip if tag.empty?
  raise "boto_version: no v* tag found (fetch the tags or set BOTO_DOCS_TAG)" if tag.empty?

  site.config["boto_version"] = tag.delete_prefix("v")
end
