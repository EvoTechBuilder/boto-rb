# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# An operation with x-boto-redirect asks fetch for a manual redirect and may return the redirect as data.
class TypeScriptRedirectTest < Minitest::Test
  OBJECT_RESPONSE = { "200" => { "description" => "ok",
                                 "content" => { "application/json" => { "schema" => { "type" => "object" } } } } }.freeze
  NO_CONTENT = { "204" => { "description" => "ok" } }.freeze
  PROBLEM = { "type" => "object", "required" => %w[title status],
              "properties" => { "title" => { "type" => "string" }, "status" => { "type" => "integer" } } }.freeze
  ID = { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }.freeze
  REDIRECT_TYPE = "{ redirect: string | null }"
  TSC_OPTIONS = %w[--noEmit --strict --target es2022 --module esnext --moduleResolution bundler --lib es2022,dom].freeze
  WEB_VITALS_TYPES = File.expand_path("../../../fixtures/type_script/web-vitals.d.ts", __dir__)
  ENV_TYPES = "interface ImportMeta { readonly env: Record<string, string | undefined>; }\n"

  def test_redirect_operation_asks_for_a_manual_redirect_and_unions_the_result
    source = client_of(document("UsersShow", OBJECT_RESPONSE, path: "/users/{id}", redirect: true, parameters: [ID]))

    assert_includes source, "usersShow: ({ id }: { id: number }) =>\n      request<{} | #{REDIRECT_TYPE}>(\"UsersShow\", " \
                            "\"GET\", `/users/${encodeURIComponent(id)}`, { redirect: true }),"
  end

  def test_redirect_without_returns_unions_void
    source = client_of(document("Me", NO_CONTENT, path: "/me", redirect: true))

    assert_includes source,
                    "me: () =>\n      request<void | #{REDIRECT_TYPE}>(\"Me\", \"GET\", `/me`, { redirect: true }),"
  end

  def test_operation_without_redirect_keeps_today_code
    source = client_of(document("Me", NO_CONTENT, path: "/me"))

    assert_includes source, "me: () =>\n      request<void>(\"Me\", \"GET\", `/me`),"
    refute_includes source, "{ redirect: true }"
  end

  def test_redirect_operation_compiles_under_strict_typescript
    skip "npx tsc indisponível (sem Node ou sem tsc instalado)" unless tsc_available?

    Dir.mktmpdir do |dir|
      write_project(dir, document("Me", NO_CONTENT, path: "/me", redirect: true))

      assert system("npx", "--no-install", "tsc", *TSC_OPTIONS, "pedidos/client.ts", "pedidos/types.ts",
                    "boto/telemetry.ts", "web-vitals.d.ts", "env.d.ts",
                    chdir: dir, out: File::NULL, err: File::NULL)
    end
  end

  private

  def document(operation_id, responses, path:, redirect: false, parameters: [])
    operation = { "operationId" => operation_id, "parameters" => parameters, "responses" => responses }
    operation["x-boto-redirect"] = true if redirect
    # The client imports Problem (the error body) from types.ts, so the document needs it, as a real one has.
    { "openapi" => "3.1.0", "info" => { "title" => "pedidos", "version" => "1" },
      "paths" => { path => { "get" => operation } },
      "components" => { "schemas" => { "Problem" => PROBLEM } } }
  end

  def client_of(document)
    files_of(document).fetch("client.ts")
  end

  def files_of(document)
    Boto::CLI::Frontend::TypeScriptClient.new(document, ref: "pedidos").files
  end

  def write_project(dir, document)
    FileUtils.mkdir_p(File.join(dir, "pedidos"))
    FileUtils.mkdir_p(File.join(dir, "boto"))
    files_of(document).each { |name, source| File.write(File.join(dir, "pedidos", name), source) }
    File.write(File.join(dir, "boto", "telemetry.ts"), Boto::CLI::Frontend::TypeScriptTelemetry.new.source)
    FileUtils.cp(WEB_VITALS_TYPES, File.join(dir, "web-vitals.d.ts"))
    File.write(File.join(dir, "env.d.ts"), ENV_TYPES)
  end

  def tsc_available?
    system("npx", "--no-install", "tsc", "--version", out: File::NULL, err: File::NULL) == true
  end
end
