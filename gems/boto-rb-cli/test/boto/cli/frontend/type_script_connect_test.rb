# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# The connect method of an operation with x-boto-socket (proposta 0080, section "Cliente TypeScript").
class TypeScriptConnectTest < Minitest::Test
  # Document helpers, used while the constants below are built.
  def self.string_object(field)
    { "type" => "object", "required" => [field], "properties" => { field => { "type" => "string" } } }
  end

  def self.ref(name) = { "$ref" => "#/components/schemas/#{name}" }

  def self.path_param(name)
    { "name" => name, "in" => "path", "required" => true, "schema" => { "type" => "integer" } }
  end

  def self.query_param(name)
    { "name" => name, "in" => "query", "required" => false, "schema" => { "type" => "integer" } }
  end

  TSC_OPTIONS = %w[--noEmit --strict --target es2022 --module esnext --moduleResolution bundler
                   --lib es2022,dom].freeze
  WEB_VITALS_TYPES = File.expand_path("../../../fixtures/type_script/web-vitals.d.ts", __dir__)
  ENV_TYPES = "interface ImportMeta { readonly env: Record<string, string | undefined>; }\n"
  ROOM_RESPONSE = { "101" => { "description" => "WebSocket" } }.freeze
  SCHEMAS = {
    "MessageSchema" => string_object("text"),
    "TypingSchema" => string_object("who"),
    "StatusSchema" => string_object("status"),
    "Problem" => { "type" => "object", "required" => %w[title status],
                   "properties" => { "title" => { "type" => "string" }, "status" => { "type" => "integer" } } }
  }.freeze
  DOCUMENT = {
    "openapi" => "3.2.0",
    "info" => { "title" => "Pedidos", "version" => "1" },
    "paths" => {
      "/rooms/{id}/live" => { "get" => {
        "operationId" => "RoomsLive",
        "parameters" => [path_param("id"), query_param("since")],
        "responses" => ROOM_RESPONSE,
        "x-boto-socket" => {
          "receives" => { "message" => ref("MessageSchema"), "in-progress" => ref("TypingSchema") },
          "sends" => { "typing" => ref("TypingSchema") }
        }
      } },
      "/lobby" => { "get" => {
        "operationId" => "LobbyLive",
        "responses" => ROOM_RESPONSE,
        "x-boto-socket" => { "receives" => { "message" => ref("MessageSchema") }, "sends" => {} }
      } },
      "/rooms/{id}/events" => { "get" => {
        "operationId" => "RoomsEvents",
        "parameters" => [path_param("id")],
        "responses" => { "200" => { "description" => "events" } },
        "x-boto-events" => { "status" => ref("StatusSchema") }
      } }
    },
    "components" => { "schemas" => SCHEMAS }
  }.freeze
  DOCUMENT_WITHOUT_SOCKET = DOCUMENT.merge("paths" => DOCUMENT["paths"].slice("/rooms/{id}/events")).freeze
  ROOM_CONNECT_TYPE = "TypedSocket<{ message: MessageSchema; \"in-progress\": TypingSchema }>"
  TYPED_USAGE = <<~TS
    import { createClient } from "./pedidos/client";

    const live = createClient().roomsLive.connect(
      { id: 7, since: 3 },
      { typing: (data) => { const who: string = data.who; } },
      { onOpen: () => {} },
    );
    live.send("message", { text: "oi" });
    live.send("in-progress", { who: "ana" });
    live.stop();
    live.done.catch(() => {});
  TS
  UNKNOWN_EVENT_USAGE = <<~TS
    import { createClient } from "./pedidos/client";

    createClient().roomsLive.connect({ id: 7 }, {}).send("nope", {});
  TS
  WRONG_DATA_USAGE = <<~TS
    import { createClient } from "./pedidos/client";

    createClient().roomsLive.connect({ id: 7 }, {}).send("message", 42);
  TS
  UNKNOWN_HANDLER_USAGE = <<~TS
    import { createClient } from "./pedidos/client";

    createClient().roomsLive.connect({ id: 7 }, { nope: () => {} });
  TS

  def test_connect_takes_params_handlers_and_options
    assert_includes client, "connect: ({ id, since }: { id: number; since?: number }, " \
                            "handlers: { typing?: (data: TypingSchema) => void }, options?: SocketOptions): " \
                            "#{ROOM_CONNECT_TYPE} =>\n"
  end

  def test_connect_opens_the_socket_with_path_query_and_cast_connection
    assert_includes client, "openSocket({ url: `${baseUrl}/rooms/${encodeURIComponent(id)}/live" \
                            "${queryString({ since })}`, headers: () => resolveHeaders(headers), " \
                            "op: \"RoomsLive\", ref }, handlers as SocketHandlers, options) as #{ROOM_CONNECT_TYPE},\n"
  end

  def test_operation_with_socket_gets_no_request_method
    refute_includes client, "roomsLive: (\n"
    refute_includes client, "\"RoomsLive\", \"GET\""
  end

  def test_socket_without_params_takes_only_handlers_and_options
    assert_includes client, "    lobbyLive: {\n      connect: (handlers: {}, options?: SocketOptions): " \
                            "TypedSocket<{ message: MessageSchema }> =>\n"
  end

  def test_event_name_that_needs_quotes_is_a_quoted_key
    assert_includes client, "\"in-progress\": TypingSchema"
  end

  def test_socket_import_appears_only_with_a_socket
    refute_includes client_of(DOCUMENT_WITHOUT_SOCKET), "../boto/sockets"
    assert_includes client_of(DOCUMENT_WITHOUT_SOCKET), "import { openEventStream } from \"../boto/events\";"
  end

  def test_events_and_socket_can_share_a_reference
    assert_includes client, "import { openSocket } from \"../boto/sockets\";"
    assert_includes client, "import type { SocketHandlers, SocketOptions, TypedSocket } from \"../boto/sockets\";"
    assert_includes client, "import { openEventStream } from \"../boto/events\";"
    assert_includes client, "    roomsEvents: {\n      subscribe: "
  end

  def test_typed_connect_compiles_under_strict_typescript
    skip_without_tsc

    assert compiles_usage?(TYPED_USAGE)
  end

  def test_unknown_event_in_send_does_not_compile
    skip_without_tsc

    refute compiles_usage?(UNKNOWN_EVENT_USAGE)
  end

  def test_wrong_data_in_send_does_not_compile
    skip_without_tsc

    refute compiles_usage?(WRONG_DATA_USAGE)
  end

  def test_unknown_handler_does_not_compile
    skip_without_tsc

    refute compiles_usage?(UNKNOWN_HANDLER_USAGE)
  end

  private

  def client
    client_of(DOCUMENT)
  end

  def client_of(document)
    Boto::CLI::Frontend::TypeScriptClient.new(document, ref: "pedidos").files.fetch("client.ts")
  end

  def skip_without_tsc
    skip "npx tsc indisponível (sem Node ou sem tsc instalado)" unless tsc_available?
  end

  def compiles_usage?(usage)
    Dir.mktmpdir do |dir|
      write_project(dir)
      File.write(File.join(dir, "usage.ts"), usage)
      compiles?(dir, "usage.ts")
    end
  end

  # The layout of src/api/: the ref's folder with its client and types, and the boto/ folder with the agents.
  def write_project(dir)
    files = Boto::CLI::Frontend::TypeScriptClient.new(DOCUMENT, ref: "pedidos").files
    FileUtils.mkdir_p(File.join(dir, "pedidos"))
    FileUtils.mkdir_p(File.join(dir, "boto"))
    files.each { |name, source| File.write(File.join(dir, "pedidos", name), source) }
    File.write(File.join(dir, "boto", "telemetry.ts"), Boto::CLI::Frontend::TypeScriptTelemetry.new.source)
    File.write(File.join(dir, "boto", "events.ts"), Boto::CLI::Frontend::TypeScriptEvents.new.source)
    File.write(File.join(dir, "boto", "sockets.ts"), Boto::CLI::Frontend::TypeScriptSockets.new.source)
    FileUtils.cp(WEB_VITALS_TYPES, File.join(dir, "web-vitals.d.ts"))
    File.write(File.join(dir, "env.d.ts"), ENV_TYPES)
  end

  def compiles?(dir, usage)
    system("npx", "--no-install", "tsc", *TSC_OPTIONS, "pedidos/client.ts", "pedidos/types.ts",
           "boto/telemetry.ts", "boto/events.ts", "boto/sockets.ts", "web-vitals.d.ts", "env.d.ts", usage,
           chdir: dir, out: File::NULL, err: File::NULL) == true
  end

  def tsc_available?
    system("npx", "--no-install", "tsc", "--version", out: File::NULL, err: File::NULL) == true
  end
end
