# frozen_string_literal: true

require "test_helper"

class TemplateTest < Minitest::Test
  Template = Boto::Web::Compiler::Template
  Text = Template::Text
  Output = Template::Output
  Error = Boto::Web::Compiler::Error

  def parse(source) = Template.parse(source, path: "page.html.erb")

  def test_if_elsif_and_else_are_branches
    node = parse("<% if a %>A<% elsif b %>B<% else %>C<% end %>").first

    assert_equal ["a", "b", nil], node.branches.map(&:first)
    assert_equal [[Text.new(html: "A", line: 1)], [Text.new(html: "B", line: 1)], [Text.new(html: "C", line: 1)]],
                 node.branches.map(&:last)
    refute node.negate
  end

  def test_unless_negates_the_first_branch
    node = parse("<% unless closed %>open<% else %>shut<% end %>").first

    assert node.negate
    assert_equal ["closed", nil], node.branches.map(&:first)
  end

  def test_each_takes_one_var
    node = parse("<% items.each do |item| %><%= item %><% end %>").first

    assert_equal "items", node.collection
    assert_equal [:item], node.vars
    refute node.with_index
    assert_equal [Output.new(source: "item", line: 1, block: nil)], node.children
  end

  def test_each_with_index_takes_two_vars
    node = parse("<% items.each_with_index do |item, i| %>x<% end %>").first

    assert_equal [:item, :i], node.vars
    assert node.with_index
  end

  def test_comment_is_dropped
    assert_equal %w[a b], parse("a<%# a note %>b").map(&:html)
  end

  def test_missing_end_reports_the_line_of_the_block
    error = assert_raises(Error) { parse("<p>\n<% if a %>\nx") }

    assert_includes error.message, "page.html.erb:2:"
  end

  def test_stray_end_reports_its_line
    error = assert_raises(Error) { parse("x\n<% end %>") }

    assert_includes error.message, "page.html.erb:2:"
  end

  def test_unknown_erb_reports_its_line
    error = assert_raises(Error) { parse("a\n\n<% x = 1 %>") }

    assert_includes error.message, "page.html.erb:3:"
  end

  def test_erb_inside_a_tag_is_an_error
    error = assert_raises(Error) { parse(%(<div class="<%= x %>">)) }

    assert_includes error.message, "page.html.erb:1:"
    assert_includes error.message, "inside an HTML tag"
  end
end
