# frozen_string_literal: true

require "test_helper"

class Boto::Web::HeadTest < Minitest::Test
  Head = Boto::Web::Head

  def test_writes_the_runtime_and_project_stylesheets_and_the_boot_script
    html = Head.html(script_name: "")

    assert_includes html, %(<link rel="stylesheet" href="/boto-web/boto-web.css">)
    assert_includes html, %(<link rel="stylesheet" href="/boto-web/app.css">)
    assert_includes html, %(<script type="module" src="/boto-web/boot.js"></script>)
  end

  def test_writes_the_csrf_meta_only_with_a_token
    assert_includes Head.html(script_name: "", csrf_token: "abc"), %(<meta name="csrf-token" content="abc">)
    refute_includes Head.html(script_name: ""), "csrf-token"
  end

  def test_the_files_load_under_the_mount_prefix_of_the_app
    html = Head.html(script_name: "/loja")

    assert_includes html, %(href="/loja/boto-web/app.css")
    assert_includes html, %(src="/loja/boto-web/boot.js")
  end

  def test_the_token_is_escaped
    html = Head.html(script_name: "", csrf_token: %("><))

    assert_includes html, %(content="&quot;&gt;&lt;")
  end
end
