# frozen_string_literal: true

require "test_helper"
require "json"
require "tmpdir"

# The subscribe method of an operation with x-boto-events (proposta 0044, section 16).
class TypeScriptSubscribeTest < Minitest::Test
  FIXTURES = File.expand_path("../../../fixtures/type_script", __dir__)
  GOLDEN = File.join(FIXTURES, "client_events.ts")
  DOCUMENT = JSON.parse(File.read(File.join(FIXTURES, "client_events_openapi.json")))
  DOCUMENT_WITHOUT_STREAM = JSON.parse(File.read(File.join(FIXTURES, "client_openapi.json")))
  WEB_VITALS_TYPES = File.join(FIXTURES, "web-vitals.d.ts")
  ENV_TYPES = "interface ImportMeta { readonly env: Record<string, string | undefined>; }\n"
  TSC_OPTIONS = %w[--noEmit --strict --target es2022 --module esnext --moduleResolution bundler --lib es2022,dom].freeze
  TYPED_USAGE = <<~TS
    import { createClient } from "./pedidos/client";

    const pedidos = createClient({ headers: async () => ({ a: "1" }) });
    const sub = pedidos.ordersUpdates.subscribe(
      { id: 42, since: 7 },
      {
        status: (data) => { const text: string = data.status; },
        item: (data) => { const id: number = data.id; },
      },
      { onOpen: () => {} },
    );
    sub.stop();
    sub.done.catch(() => {});
  TS
  WRONG_HANDLER_USAGE = <<~TS
    import { createClient } from "./pedidos/client";

    createClient().ordersUpdates.subscribe({ id: 42 }, { status: (data: number) => {} });
  TS

  def test_events_client_matches_golden
    assert_equal File.read(GOLDEN), client
  end

  def test_operation_with_events_gets_no_request_method
    refute_includes client, "ordersUpdates: ("
    refute_includes client, "\"OrdersUpdates\", \"GET\""
  end

  def test_subscribe_takes_params_handlers_and_options
    assert_includes client, "subscribe: ({ id, since }: { id: number; since?: number }, " \
                            "handlers: { status?: (data: StatusSchema) => void; item?: (data: ItemSchema) => void }, " \
                            "options?: SubscribeOptions): Subscription =>"
  end

  def test_subscribe_builds_the_url_with_path_and_query
    assert_includes client, "url: `${baseUrl}/orders/${encodeURIComponent(id)}/events${queryString({ since })}`"
  end

  def test_subscribe_resolves_headers_on_each_connection_and_names_the_ref_and_operation
    assert_includes client, "headers: () => resolveHeaders(headers), op: \"OrdersUpdates\", ref }"
  end

  def test_events_import_appears_only_with_a_stream
    refute_includes client_of(DOCUMENT_WITHOUT_STREAM), "../boto/events"
    assert_includes client, "import { openEventStream } from \"../boto/events\";"
  end

  def test_event_types_come_from_the_components
    assert_includes Boto::CLI::Frontend::TypeScriptTypes.new(DOCUMENT).source, "export interface StatusSchema {"
  end

  def test_typed_subscribe_compiles_under_strict_typescript
    skip "npx tsc indisponível (sem Node ou sem tsc instalado)" unless tsc_available?

    Dir.mktmpdir do |dir|
      write_project(dir)
      File.write(File.join(dir, "usage.ts"), TYPED_USAGE)

      assert compiles?(dir, "usage.ts")
    end
  end

  def test_wrong_handler_type_does_not_compile
    skip "npx tsc indisponível (sem Node ou sem tsc instalado)" unless tsc_available?

    Dir.mktmpdir do |dir|
      write_project(dir)
      File.write(File.join(dir, "usage.ts"), WRONG_HANDLER_USAGE)

      refute compiles?(dir, "usage.ts")
    end
  end

  private


  def client
    client_of(DOCUMENT)
  end

  def client_of(document)
    Boto::CLI::Frontend::TypeScriptClient.new(document, ref: "pedidos").files.fetch("client.ts")
  end

  # The layout of src/api/: the ref's folder with its client and types, and the boto/ folder with the agents.
  def write_project(dir)
    files = Boto::CLI::Frontend::TypeScriptClient.new(DOCUMENT, ref: "pedidos").files
    FileUtils.mkdir_p(File.join(dir, "pedidos"))
    FileUtils.mkdir_p(File.join(dir, "boto"))
    files.each { |name, source| File.write(File.join(dir, "pedidos", name), source) }
    File.write(File.join(dir, "boto", "telemetry.ts"), Boto::CLI::Frontend::TypeScriptTelemetry.new.source)
    File.write(File.join(dir, "boto", "events.ts"), Boto::CLI::Frontend::TypeScriptEvents.new.source)
    FileUtils.cp(WEB_VITALS_TYPES, File.join(dir, "web-vitals.d.ts"))
    File.write(File.join(dir, "env.d.ts"), ENV_TYPES)
  end

  def compiles?(dir, usage)
    system("npx", "--no-install", "tsc", *TSC_OPTIONS, "pedidos/client.ts", "pedidos/types.ts",
           "boto/telemetry.ts", "boto/events.ts", "web-vitals.d.ts", "env.d.ts", usage,
           chdir: dir, out: File::NULL, err: File::NULL) == true
  end

  def tsc_available?
    system("npx", "--no-install", "tsc", "--version", out: File::NULL, err: File::NULL) == true
  end
end
