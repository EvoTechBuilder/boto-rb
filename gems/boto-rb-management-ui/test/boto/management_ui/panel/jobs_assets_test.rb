# frozen_string_literal: true

require "test_helper"

module Boto
  module ManagementUi
    # The jobs tab is plain script: these check the shipped text, the way the panel tests check the other tabs.
    class JobsAssetsTest < Minitest::Test
      def script = Panel.script

      def test_the_jobs_tab_is_listed_after_runtime
        assert_includes script, %(["runtime", "Runtime"], ["jobs", "Jobs"]])
      end

      def test_the_jobs_tab_reads_the_filtered_json_and_sends_actions_with_the_panel_header
        assert_includes script, "/jobs.json"
        assert_includes script, %("job=" + encodeURIComponent(job))
        assert_includes script, %("/jobs/" + encodeURIComponent(item.id) + "/" + verb)
        assert_includes script, %(headers: { "X-Boto-Panel": "1" })
        assert_includes script, %(credentials: "same-origin")
      end

      def test_the_jobs_scripts_load_before_main_and_after_runtime
        runtime = script.index("// ---------- Jobs tab ----------")

        assert_operator runtime, :>, script.index("function runtimePane")
        assert_operator runtime, :<, script.index("// ---------- Tabs and period ----------")
      end

      def test_the_jobs_tab_never_writes_html_from_data
        refute_match(/\.innerHTML\s*=|insertAdjacentHTML/, script)
      end

      def test_the_jobs_tab_names_the_states_and_the_stale_warning
        [
          "enviado", "feito", "recusado: o job não está mais em falha", "sem resposta do projeto",
          "Nenhum processo de jobs enviou dados recentemente", "mostrando ", "Ainda não chegaram dados"
        ].each do |text|
          assert_includes script, text
        end
      end

      def test_the_stylesheet_has_the_jobs_classes
        stylesheet = Panel.stylesheet

        selectors = %w[.jobs-section .jobs-section__title .jobs-action .jobs-action__error .jobs-warning .jobs-filter]
        selectors.each do |selector|
          assert_includes stylesheet, selector
        end
      end
    end
  end
end
