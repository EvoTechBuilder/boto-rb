---
name: sync-claude-context
description: Use ao concluir um plano (passo final da implement-feature) ou quando pedirem para sincronizar o contexto do Claude. Confere se a mudança exige criar ou atualizar skills, rules e agentes em .claude/ e atualiza o CLAUDE.md.
---

# Sincronizar o contexto do Claude

Depois que um plano é concluído, o `CLAUDE.md` e os arquivos de `.claude/`
precisam descrever o código como ele está agora. Um contexto desatualizado
faz a próxima tarefa partir de premissas erradas.

## 1. Levantar o que mudou

- Leia o plano concluído (`docs/plans/...`) e as propostas que ele cita
  (`docs/proposals/...`).
- Liste os commits do plano (`git log --oneline` desde o commit que criou o
  plano) e os arquivos tocados (`git diff --stat <base>..HEAD`).
- Anote o que é novo ou mudou: gems, pastas, comandos do CLI, DSL (Botofile,
  endpoint, `config/app.rb`), plugins e ordem, templates, arquivos gerados nas
  solutions, convenções de teste ou de performance.

## 2. Atualizar o `CLAUDE.md`

Percorra cada seção e ajuste só o que o plano mudou:

- **Conceitos centrais**, **Templates**, **CLI** e **Estrutura de pastas**
  (solution, projeto e repositório do Boto): comandos, arquivos e pastas
  novos ou removidos.
- **Core do framework** e **Segurança**: DSL, ciclo do request, ordem dos
  plugins (grupos global e de endpoint; não há ordem fixa).
- **Roadmap**: versão atual, o que entrou em "Sem versão ainda" e o que mudou
  em "Em andamento" e "Depois".
- **Convenções** e **Como o Claude trabalha**: regras novas que o plano
  firmou.

Regras: texto em português; nomes de arquivos, pastas e código em inglês;
nunca mencionar .NET; não duplicar o que a rule ou a skill já detalha, só
apontar para ela.

## 3. Conferir `.claude/`

Para cada arquivo, decida se fica como está, se precisa de ajuste ou se falta
um arquivo novo:

- **Rules** (`.claude/rules/*.md`):
  - os `paths:` ainda cobrem as pastas certas (gem nova, pasta nova de
    código, template novo)?
  - o conteúdo ainda é verdadeiro (ordem dos plugins, convenções, comandos)?
  - a mudança criou uma área com convenções próprias que merece rule nova
    (ex.: templates de Dockerfile, scripts `bin/`)?
- **Skills** (`.claude/skills/*/SKILL.md`):
  - comandos, caminhos e listas citados ainda existem? (ex.: scopes da skill
    `commit` com a gem nova; passos do `new-plugin`; cenários do
    `benchmark`)
  - surgiu um fluxo repetível que vale virar skill nova?
- **Agentes** (`.claude/agents/*.md`): o `task-runner` precisa conhecer uma
  convenção nova (comando de teste, pasta, regra)?

- **Site** (`site/`): a página do guia, a referência (`reference/cli.md`,
  `reference/plugins.md`, `configuration.md`, `environment.md`) e o tutorial
  descrevem o que o plano mudou, nas duas línguas? Rode a prova da
  `.claude/rules/docs-site.md`.

Crie arquivo novo só quando houver uma convenção ou um fluxo que vai se
repetir; uma mudança pontual não justifica.

## 4. Procurar referências mortas

Confira que os caminhos e comandos citados no `CLAUDE.md` e em `.claude/`
existem. Por exemplo, para cada caminho entre crases que pareça arquivo ou
pasta do repositório, verifique se ele existe; para cada `boto <comando>`,
verifique se o comando está registrado no CLI. Corrija ou remova o que não
existir mais.

## 5. Fechar

- Mostre ao usuário, em português, o que mudou em cada arquivo e o que foi
  conferido e ficou igual.
- Se nada precisou mudar, diga isso explicitamente.
- Faça o commit pela skill `commit` (ex.:
  `docs: sync claude instructions with <feature>`), separado dos commits do
  plano.
