# frozen_string_literal: true

require "test_helper"

class Boto::CLI::Credentials::EditorTest < Minitest::Test
  PATH = "credentials.yml"

  def test_visual_wins_over_editor
    seen = []
    editor = build_editor({ "VISUAL" => "code --wait", "EDITOR" => "vim" }, seen)

    editor.edit(PATH)

    assert_equal [["code", "--wait", PATH]], seen
  end

  def test_blank_visual_falls_back_to_editor
    seen = []

    build_editor({ "VISUAL" => "  ", "EDITOR" => "vim" }, seen).edit(PATH)

    assert_equal [["vim", PATH]], seen
  end

  def test_no_editor_raises_with_the_hint
    error = assert_raises(Boto::CLI::Error) { build_editor({}, []).edit(PATH) }

    assert_equal %(no editor: set VISUAL or EDITOR, e.g. EDITOR="code --wait" boto credentials edit), error.message
  end

  def test_unbalanced_quote_raises_an_error
    error = assert_raises(Boto::CLI::Error) { build_editor({ "EDITOR" => %(vim "x) }, []).edit(PATH) }

    assert_equal "VISUAL or EDITOR is not a valid command line", error.message
  end

  private

  def build_editor(env, seen)
    runner = ->(*command) { (seen << command) && true }
    Boto::CLI::Credentials::Editor.new(env: env, process_runner: runner)
  end
end
