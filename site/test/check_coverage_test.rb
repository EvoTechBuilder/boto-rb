# frozen_string_literal: true

require "test_helper"
require_relative "../script/check_coverage"

class CoverageCheckTest < Minitest::Test
  CLI_FILE = "gems/boto-rb-cli/lib/boto/cli/commands/add.rb"
  RUN_FILE = "gems/boto-rb-cli/lib/boto/cli/commands/run.rb"
  PUBSUB_FILE = "gems/boto-rb/lib/boto/plugins/pub_sub.rb"
  RATE_LIMIT_FILE = "gems/boto-rb-security/lib/boto/plugins/rate_limit.rb"
  NESTED_FILE = "gems/boto-rb-security/lib/boto/plugins/rate_limit/memory_store.rb"

  def setup
    @root = Dir.mktmpdir
    write(CLI_FILE, "class Add < Command\nend\n")
    write(RUN_FILE, "class Run < Command\nend\n")
    write(PUBSUB_FILE, "class PubSub < Boto::Plugin\n  def self.plugin_name = :pubsub\nend\n")
    write(RATE_LIMIT_FILE, "class RateLimit < Boto::Plugin\nend\n")
    write(NESTED_FILE, "class RateLimit < Boto::Plugin\nend\n")
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def write(relative, content)
    path = File.join(@root, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end

  def check = CoverageCheck.new(root: @root)

  def covered_references
    write("site/reference/cli.md", "# CLI\n\n## `boto add`\n\n### `boto run`\n")
    write("site/reference/plugins.md", "# Plugins\n\n## `:pubsub`\n\n### `:rate_limit`\n")
  end

  def test_everything_covered
    covered_references

    assert_empty check.missing
  end

  def test_reports_missing_command
    write("site/reference/cli.md", "## `boto add`\n")
    write("site/reference/plugins.md", "## `:pubsub`\n## `:rate_limit`\n")

    assert_equal ["boto run is not a heading in site/reference/cli.md"], check.missing
  end

  def test_reports_missing_plugin
    write("site/reference/cli.md", "## `boto add`\n## `boto run`\n")
    write("site/reference/plugins.md", "## `:pubsub`\n")

    assert_equal [":rate_limit is not a heading in site/reference/plugins.md"], check.missing
  end

  def test_reports_missing_reference_files
    assert_equal ["site/reference/cli.md does not exist", "site/reference/plugins.md does not exist"],
                 check.missing
  end

  def test_command_mentioned_outside_a_heading_is_missing
    write("site/reference/cli.md", "Use `boto add` to start.\n## `boto run`\n")
    write("site/reference/plugins.md", "## `:pubsub`\n## `:rate_limit`\n")

    assert_equal ["boto add is not a heading in site/reference/cli.md"], check.missing
  end

  def test_command_names_come_from_class_names
    assert_equal %w[add run], check.commands.sort
  end

  def test_plugin_names_follow_plugin_name_and_class_name
    assert_equal %w[pubsub rate_limit], check.plugins.sort
  end

  def test_reports_a_gem_out_of_the_overview
    covered_references
    write("gems/boto-rb/boto-rb.gemspec", "")
    write("gems/boto-rb-ui/boto-rb-ui.gemspec", "")
    write("site/gems/index.md", "| Gem |\n| `boto-rb` | The core. |\nSee `boto-rb-ui`.\n")

    assert_equal ["boto-rb-ui is not in the table of site/gems/index.md"], check.missing
  end

  def test_nested_plugin_files_are_ignored
    assert_equal 2, check.plugins.size
  end
end
