# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "open3"

# Compiles sockets.ts and runs its node:test suite for real. Commonjs output lets node load the extensionless
# "./telemetry" import of the compiled module.
class TypeScriptSocketsRuntimeTest < Minitest::Test
  FIXTURES = File.expand_path("../../../fixtures/type_script", __dir__)
  STUB = File.join(FIXTURES, "events_telemetry_stub.ts")
  SUITE = File.join(FIXTURES, "sockets.test.mjs")
  COMPILE = %w[--strict --target es2022 --module commonjs --outDir out].freeze

  def test_the_socket_reader_passes_the_node_suite
    skip "node ou tsc indisponível (sem Node ou sem tsc instalado)" unless node_available? && tsc_available?

    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "sockets.ts"), Boto::CLI::Frontend::TypeScriptSockets.new.source)
      FileUtils.cp(STUB, File.join(dir, "telemetry.ts"))
      FileUtils.cp(SUITE, dir)
      File.write(File.join(dir, "package.json"), "{\"type\": \"commonjs\"}\n")

      output, status = execute(dir, "npx", "--no-install", "tsc", *COMPILE, "sockets.ts", "telemetry.ts")
      assert_predicate status, :success?, output

      output, status = execute(dir, "node", "--test", "--test-reporter=tap", "sockets.test.mjs")
      assert_predicate status, :success?, output
      assert_match(/^# pass [1-9]\d*$/, output)
      assert_match(/^# fail 0$/, output)
    end
  end

  private

  def execute(dir, *command)
    output, status = Open3.capture2e(*command, chdir: dir)
    [output.force_encoding(Encoding::UTF_8), status]
  end

  def node_available? = system("node", "--version", out: File::NULL, err: File::NULL) == true

  def tsc_available?
    system("npx", "--no-install", "tsc", "--version", out: File::NULL, err: File::NULL) == true
  end
end
