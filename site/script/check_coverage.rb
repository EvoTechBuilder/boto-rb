# frozen_string_literal: true

# Checks that every CLI command and every plugin of the gems appears in the reference pages.
# Reads source files only; it never loads the Boto gems.
class CoverageCheck
  COMMANDS_GLOB = "gems/boto-rb-cli/lib/boto/cli/commands/*.rb"
  PLUGINS_GLOB = "gems/*/lib/boto/plugins/*.rb"
  CLI_REFERENCE = "site/reference/cli.md"
  PLUGINS_REFERENCE = "site/reference/plugins.md"
  COMMAND_CLASS = /^\s*class (\w+) < Command\b/
  PLUGIN_CLASS = /^\s*class (\w+) < Boto::Plugin\b/
  PLUGIN_NAME = /^\s*def self\.plugin_name = :(\w+)/
  HEADING = /^###? /

  def initialize(root:)
    @root = root
  end

  # Human-readable lines, one per gap; empty when the reference covers everything.
  def missing
    missing_in(CLI_REFERENCE, commands.map { |name| "boto #{name}" }) +
      missing_in(PLUGINS_REFERENCE, plugins.map { |name| ":#{name}" })
  end

  def commands
    source_files(COMMANDS_GLOB).map { |path| command_name(File.read(path)) }
  end

  def plugins
    source_files(PLUGINS_GLOB).map { |path| plugin_name(File.read(path)) }
  end

  private

  def source_files(glob)
    Dir.glob(File.join(@root, glob)).sort
  end

  def command_name(source)
    class_name = source[COMMAND_CLASS, 1] or raise ArgumentError, "no command class found"
    class_name.downcase
  end

  # Boto::Plugin#plugin_name: an explicit `def self.plugin_name = :x` wins, otherwise the class name underscored.
  def plugin_name(source)
    explicit = source[PLUGIN_NAME, 1]
    return explicit if explicit

    class_name = source[PLUGIN_CLASS, 1] or raise ArgumentError, "no plugin class found"
    class_name.gsub(/([A-Z]+)([A-Z][a-z])/, '\1_\2').gsub(/([a-z\d])([A-Z])/, '\1_\2').downcase
  end

  def missing_in(reference, expected)
    path = File.join(@root, reference)
    return ["#{reference} does not exist"] unless File.file?(path)

    headings = File.readlines(path).grep(HEADING)
    expected.reject { |item| headings.any? { |line| line.include?("`#{item}`") } }
            .map { |item| "#{item} is not a heading in #{reference}" }
  end
end

if $PROGRAM_NAME == __FILE__
  root = File.expand_path("../..", __dir__)
  problems = CoverageCheck.new(root: root).missing
  if problems.empty?
    puts "Reference covers every command and plugin."
    exit 0
  end

  puts "Reference is missing #{problems.size} item(s):"
  problems.each { |problem| puts "  - #{problem}" }
  exit 1
end
