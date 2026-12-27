# frozen_string_literal: true

require "test_helper"
require "zlib"
require "stringio"

class StylesheetTest < Minitest::Test
  CSS_PATH = File.expand_path("../lib/boto/ui/core/src/assets/application.css", __dir__)
  CSS = File.read(CSS_PATH)
  LAYER_OPEN = "@layer components {"
  GZIP_LIMIT = 3 * 1024
  AA_RATIO = 4.5
  CLASSES = %w[
    ui-button ui-badge ui-alert ui-card ui-table ui-field ui-input ui-dialog ui-dialog-title
    ui-select ui-select-button ui-select-list ui-select-item ui-select-label ui-select-line
  ].freeze
  PAIRS = [
    %w[--ui-foreground --ui-background],
    %w[--ui-muted-foreground --ui-background],
    %w[--ui-primary-foreground --ui-primary],
    %w[--ui-destructive-foreground --ui-destructive],
    %w[--ui-destructive --ui-background]
  ].freeze

  def css_without_comments = CSS.gsub(%r{/\*.*?\*/}m, "")

  def test_every_rule_is_inside_the_components_layer
    code = css_without_comments.strip

    assert code.start_with?(LAYER_OPEN)
    assert layer_closes_only_at_the_end?(code.delete_prefix(LAYER_OPEN))
  end

  def test_every_class_of_the_table_exists
    CLASSES.each { |name| assert_match(/\.#{name}\b/, CSS, "missing .#{name}") }
  end

  def test_the_stylesheet_is_small_enough
    assert_operator gzip_size, :<=, GZIP_LIMIT
  end

  def test_text_pairs_have_aa_contrast_in_both_themes
    themes.each do |theme, tokens|
      PAIRS.each do |text, background|
        ratio = contrast(tokens.fetch(text), tokens.fetch(background))
        assert_operator ratio, :>=, AA_RATIO, "#{theme}: #{text} on #{background} is #{ratio.round(2)}"
      end
    end
  end

  private

  # The braces after the layer opens: the depth must stay above zero until the last character closes the layer.
  def layer_closes_only_at_the_end?(body)
    depth = 1
    last = body.length - 1
    body.each_char.with_index.all? do |char, index|
      depth += 1 if char == "{"
      depth -= 1 if char == "}"
      depth.positive? || index == last
    end && depth.zero?
  end

  def gzip_size
    io = StringIO.new
    Zlib::GzipWriter.wrap(io) { |gz| gz.write(CSS) }
    io.string.bytesize
  end

  def themes
    light = tokens_in(":root")
    { "light" => light, "dark" => light.merge(tokens_in('[data-theme="dark"]')) }
  end

  def tokens_in(selector)
    block = css_without_comments[/#{Regexp.escape(selector)} \{(.*?)\}/m, 1]
    block.scan(/(--ui-[\w-]+):\s*(#[0-9a-fA-F]{6})\s*;/).to_h
  end

  def contrast(hex_a, hex_b)
    light_a, light_b = [luminance(hex_a), luminance(hex_b)].sort.reverse
    (light_a + 0.05) / (light_b + 0.05)
  end

  def luminance(hex)
    channels = hex.delete("#").scan(/../).map { |pair| linear(pair.to_i(16) / 255.0) }
    (0.2126 * channels[0]) + (0.7152 * channels[1]) + (0.0722 * channels[2])
  end

  def linear(value)
    value <= 0.03928 ? value / 12.92 : ((value + 0.055) / 1.055)**2.4
  end
end
