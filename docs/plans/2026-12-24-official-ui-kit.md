# Kit de UI oficial

Status: concluído (2026-12-24).
Proposta: [0083](../proposals/0083-official-ui-kit.md).

**Objetivo:** entregar a gem `boto-rb-ui`, com classes CSS para as peças que só
têm aparência e o componente `ui-dialog`.

**Fora de escopo:** o que a proposta lista, e o `kitchen` com o kit (depois da
publicação da gem).

## Task 0: corrigir os bugs da 0069 (concluída)

Commits `fix: make the props, the key and the content of component tags work` e
`docs(site): document the props of a component's tag`.

## Task 1: a gem

- **Arquivos:** tudo em `gems/boto-rb-ui/`, como na proposta.
- **Testes:** `test/kit_test.rb`, `test/components/dialog_test.rb` e
  `test/stylesheet_test.rb`.
- **Comando:** `cd gems/boto-rb-ui && bundle exec rake test`.
- **Depende de:** task 0.

## Task 2: a gem no repositório

- **Arquivos:** `Gemfile`, `Gemfile.lock`, `Rakefile`,
  `.github/workflows/ci.yml`, `.claude/skills/release/`,
  `.claude/skills/commit/SKILL.md`.
- **Pronto quando:** `bundle exec rake test` inclui a gem e o lock mantém a
  plataforma `ruby`.
- **Depende de:** task 1.

## Task 3: prova no navegador

- **Arquivos:** `gems/boto-rb-web/test/e2e/ui.spec.js` e a página `/ui` da
  fixture `shop`.
- **Comando:** `cd gems/boto-rb-web && npx playwright test ui.spec.js`.
- **Depende de:** tasks 1 e 2.

## Task 4: documentação

- **Arquivos:** `site/guide/views.md` e `site/pt-BR/guide/views.md` (seção do
  kit oficial), `README.md`, `CHANGELOG.md`, `CLAUDE.md`.
- **Comando:** a prova do site em `.claude/rules/docs-site.md`.
- **Depende de:** task 1 (os nomes das classes estão na proposta, então roda em
  paralelo).

## Task 5: fechar

Suíte completa com e sem YJIT, RuboCop, runtime dentro do orçamento, PR, CI,
merge e CI da `main`.
