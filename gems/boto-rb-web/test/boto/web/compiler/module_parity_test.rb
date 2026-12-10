# frozen_string_literal: true

require "test_helper"
require "json"
require "open3"
require "tmpdir"
require "fileutils"
require "support/templates/renderer_cart"
require "support/templates/renderer_page"
require "support/templates/renderer_badge"
require "support/templates/scoped_badge"
require "support/templates/writer_unbound_page"
require "support/templates/renderer_helper"
require "support/templates/renderer_csrf"
require "support/templates/writer_param_page"
require "support/view_builder"

# The browser module must render the same HTML as the server, byte for byte, once the server's block contents
# and the children's contents and snapshots are left out (the browser keeps those).
class ModuleParityTest < Minitest::Test
  include ViewBuilder

  SECRET = "0123456789abcdef0123456789abcdef-parity"
  KEY = Boto::Web::SecretKey.subkey(:snapshot, secret: SECRET)
  ROOT = File.expand_path("../../../..", __dir__)
  ASSETS = File.join(ROOT, "assets", "boto-web")
  REGISTRY = Boto::Web::Registry.new(components: [RendererBadge, ScopedBadge])
  NODE = system("node", "--version", out: File::NULL, err: File::NULL) == true
  TAG = %r{<(/?)([a-zA-Z][\w-]*)([^<>]*)>}
  ITEMS = [{ id: 1, name: "Caf<script>", price: BigDecimal("10") }].freeze
  # Runs the module in node: the state is hydrated by the module's own types, computeds are getters.
  SCRIPT = <<~JS
    import { pathToFileURL } from "node:url";
    const [modulePath, json, hydratePath] = process.argv.slice(1);
    const { hydrate } = await import(hydratePath);
    const mod = await import(pathToFileURL(modulePath).href);
    const values = JSON.parse(json);
    const $ = {};
    for (const [name, type] of Object.entries(mod.types)) $[name] = hydrate(type, values[name]);
    for (const [name, compute] of Object.entries(mod.computeds)) {
      Object.defineProperty($, name, { get: () => compute($), enumerable: true });
    }
    $.$pending = () => false;
    process.stdout.write(mod.render($));
  JS

  def test_a_client_helper_renders_the_same_in_the_browser
    helpers = Boto::Web::ProjectHelpers.new([RendererClientShout])
    renderer = Boto::Web::Renderer.new(snapshot: Boto::Web::Snapshot.new(key: KEY, ttl: 12 * 3600), registry: REGISTRY,
                                       helpers: helpers.modules, client_helper_names: helpers.client_helper_names)

    assert_parity RendererHelper.build(word: "oi"), renderer:, client_helpers: helpers.client_helpers
  end

  # No session on either side: the token is empty in both, since node has no document with the meta.
  def test_the_csrf_token_renders_the_same_without_a_session
    assert_parity RendererCsrf.build
  end

  def setup
    @renderer = Boto::Web::Renderer.new(snapshot: Boto::Web::Snapshot.new(key: KEY, ttl: 12 * 3600),
                                        registry: REGISTRY, scope: ->(klass) { Boto::Web::ScopedCss.attribute(klass) })
  end

  def test_the_cart_open_with_items_and_a_coupon
    assert_parity RendererCart.build(open: true, items: ITEMS, coupon: "ABC", error: "oops", link: "https://loja.test/x")
  end

  def test_the_cart_open_and_empty_hides_the_coupon_and_drops_a_javascript_link
    assert_parity RendererCart.build(open: true, items: [], coupon: "x", link: "javascript:alert(1)")
  end

  def test_the_cart_closed_renders_no_panel
    assert_parity RendererCart.build(open: false, items: ITEMS, link: " JavaScript:void(0)")
  end

  def test_decimals_keep_their_text_and_the_total_is_exact
    items = [{ id: 1, name: "Pão", price: BigDecimal("12.5") }, { id: 2, name: "Leite", price: BigDecimal("0.10") }]

    assert_parity RendererCart.build(open: true, items:, coupon: "", error: "a \"quoted\" 'error' & <b>")
  end

  def test_the_page_with_children_leaves_their_render_to_the_server
    assert_parity RendererPage.build(open: true, items: ITEMS)
  end

  def test_the_page_without_items
    assert_parity RendererPage.build(open: false, items: [])
  end

  def test_a_component_with_css_carries_its_scope_on_every_tag
    assert_parity ScopedBadge.build(label: "Novo")
  end

  def test_a_child_the_parent_passes_no_input_gets_null
    assert_parity WriterUnboundPage.build
  end

  def test_a_view_param_renders_the_same_in_the_browser
    assert_parity build_view(WriterParamPage, id: 7)
  end

  private

  def assert_parity(instance, renderer: @renderer, client_helpers: {})
    skip "node is not installed" unless NODE

    expected = normalize(renderer.render(instance))

    assert_equal expected, render_in_browser(instance, client_helpers:)
  end

  # The app's layout: the module sits in boto-web/components/, so its relative imports reach the runtime's files.
  def render_in_browser(instance, client_helpers: {})
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(ASSETS, File.join(dir, "boto-web"))
      path = File.join(dir, "boto-web", "components", "component.mjs")
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, module_source(instance.class, client_helpers:))
      hydrate = "file://#{File.join(dir, 'boto-web', 'template', 'hydrate.js')}"
      stdout, stderr, status = Open3.capture3("node", "--input-type=module", "-e", SCRIPT, path,
                                              JSON.generate(dumped(instance)), hydrate)
      assert status.success?, stderr
      stdout.force_encoding(Encoding::UTF_8)
    end
  end

  def module_source(klass, client_helpers: {})
    Boto::Web::Compiler::ModuleWriter.new(klass, registry: REGISTRY, scope: Boto::Web::ScopedCss.attribute(klass),
                                                 client_helpers:).source
  end

  # The values as the snapshot dumps them: what the browser receives, params included.
  def dumped(instance)
    definition = instance.class.definition
    [*Boto::Web::Snapshot::Inputs.items(instance.class), *definition.states.values].to_h do |item|
      value = instance.public_send(item.name)
      [item.name.to_s, value.nil? ? nil : item.type.dump(value)]
    end
  end

  # Leaves out the snapshots and the contents the browser does not keep.
  def normalize(html) = hollow(html.gsub(/ data-snapshot="[^"]*"/, ""))

  def hollow(html)
    out = +""
    pos = 0
    while (open = next_kept(html, pos))
      out << html[pos...open.end(0)] << "</#{open[2]}>"
      pos = closing_end(html, open)
    end
    out << html[pos..]
  end

  def next_kept(html, pos)
    match = TAG.match(html, pos)
    until match.nil? || (match[1].empty? && kept?(match))
      match = TAG.match(html, match.end(0))
    end
    match
  end

  def kept?(match) = match[2] == "boto-block" || match[3].include?("data-component=")

  # The end of the element's closing tag, counting the nested elements of the same name.
  def closing_end(html, open)
    name = open[2]
    depth = 1
    pos = open.end(0)
    loop do
      tag = TAG.match(html, pos) or raise "#{name} is not closed"
      pos = tag.end(0)
      next unless tag[2] == name

      depth += tag[1].empty? ? 1 : -1
      return pos if depth.zero?
    end
  end
end
