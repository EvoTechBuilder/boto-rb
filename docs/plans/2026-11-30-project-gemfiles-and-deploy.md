# Plano: Gemfile por projeto, deploy e pasta bin/

Status: concluído (2026-11-30)

Propostas aprovadas: [0029](../proposals/0029-project-gemfiles-and-deploy.md)
(Gemfile por projeto, `boto bundle`, `boto deploy`) e
[0030](../proposals/0030-bin-scripts.md) (`bin/`, `BOTO_PROJECT`,
`boto console`).

## Objetivo

Cada projeto declara as próprias gems; o Boto junta tudo numa resolução única
(`Gemfile.projects` + um `Gemfile.lock`); cada serviço vira uma imagem só com
seu código, refs e gems, a partir de um Dockerfile gerado pelo `boto add`; e a
solution e cada projeto ganham `bin/` com `boto`, `setup`, `console` e `dev`.

## Fora de escopo

Os itens de "Compatibilidade" e "Alternativas descartadas" das propostas:
migração de solutions antigas (1.0), Dockerfile de `microservice`/`worker`/
`gateway`, migrations no deploy, `boto build`, cache do Dockerfile, checagem
de gems usadas no código Ruby (só plugins).

## Tasks

Comando de teste (com e sem `RUBY_YJIT_ENABLE=1`; `rtk bypass` evita o
wrapper que carrega a gem instalada):
`cd gems/<gem> && rtk bypass bundle exec rake test`

### 1. `Boto::Project#bundle_group`

- **Arquivos:** `gems/boto-rb/lib/boto/solution/project.rb`,
  `gems/boto-rb/test/boto/solution/project_test.rb`.
- **O quê:** `BUNDLE_GROUP_PREFIX = "boto_project_"`; `bundle_group` devolve
  `:"boto_project_<nome>"`.
- **Testes:** nome simples, nome com `_`, projeto `test` não vira `:test`.
- **Depende de:** nada.

### 2. Leitura do Gemfile de um projeto

- **Arquivos:** `gems/boto-rb-cli/lib/boto/cli/support/project_gemfile.rb`,
  `gems/boto-rb-cli/test/boto/cli/support/project_gemfile_test.rb`.
- **O quê:** avalia o Gemfile do projeto com `Bundler::Dsl` e devolve
  declarações (`name`, `requirements`, `source` normalizada: rubygems,
  servidor, git+ref, path relativo à raiz; `require`, `platforms`, `file`,
  `line`). `source` global diferente de rubygems.org vira fonte de cada gem
  sem fonte própria. Arquivo ausente = nenhuma declaração.
- **Testes:** gem simples; versão; bloco `source`; `source` global diferente;
  `git:` com `tag`; `path:` reescrito; `require: false`; arquivo ausente; erro
  de sintaxe cita o arquivo.
- **Depende de:** nada.

### 3. Junção e conflitos

- **Arquivos:** `gems/boto-rb-cli/lib/boto/cli/support/gemfile_merger.rb` e
  teste.
- **O quê:** recebe declarações por projeto (com `bundle_group`), os nomes da
  raiz e a versão do Boto; devolve o texto do `Gemfile.projects` (cabeçalho,
  gems e grupos em ordem alfabética) ou levanta `GemfileConflict` com todas as
  origens. Regras da tabela da proposta 0029 (restrições combinadas;
  incompatíveis por interseção de intervalos de `Gem::Requirement`; fontes e
  opções iguais; `boto-rb-*` sem versão recebe a da solution; gem da raiz é
  erro).
- **Testes:** um caso por linha da tabela; saída determinística.
- **Depende de:** 1 e 2.

### 4. `boto bundle`

- **Arquivos:** `commands/bundle.rb`, registro no `runner.rb`, teste.
- **O quê:** junta os Gemfiles, lê os nomes do `Gemfile` da raiz (avaliado
  sem o `eval_gemfile "Gemfile.projects"`), escreve `Gemfile.projects`,
  mostra `+`/`-`/`~` por gem e roda `bundle <argv>` (padrão `install`) por um
  executor injetado. Conflito: não escreve nem roda.
- **Testes:** gera; repassa argumentos; conflito; segunda execução não muda.
- **Depende de:** 3.

### 5. `boto new` e `boto add` (Gemfiles, Dockerfile, `.dockerignore`)

- **Arquivos:** `templates/solution/Gemfile.erb`,
  `templates/solution/Gemfile.projects.erb`, `templates/solution/.dockerignore`,
  `templates/webapi/Gemfile.erb`, `templates/webapi/Dockerfile.erb`,
  `commands/new.rb`, `commands/add.rb`, `support/database_setup.rb`,
  `support/database_gems.rb`, `support/model_builder.rb`, testes de `new`,
  `add`, `generate`.
- **O quê:** raiz só com o framework e `eval_gemfile "Gemfile.projects"`;
  `Gemfile.projects` vazio com cabeçalho; `boto add` escreve
  `boto-rb-security`, `boto-rb-data` e o driver no Gemfile do projeto,
  regenera `Gemfile.projects` (sem rodar o Bundler) e avisa "Run
  `boto bundle`"; Dockerfile do webapi da proposta 0029 (`PROJECT`,
  `RUBY_VERSION` do `.ruby-version`, pacotes por banco); `.dockerignore` criado
  se faltar; `boto generate model` procura `boto-rb-data` no Gemfile do
  projeto.
- **Testes:** arquivos da solution nova; Gemfile do projeto; Dockerfile por
  banco (`ARG PROJECT` no estágio de build, `USER` não root);
  `.dockerignore` criado uma vez; model sem `boto-rb-data` segue sem
  repository/migration.
- **Depende de:** 4.

### 6. `boto deploy prepare`

- **Arquivos:** `commands/deploy.rb`, `support/deploy_bundle.rb`,
  `support/botofile_editor.rb` (`keep_projects` via Prism), registro no
  `runner.rb`, testes.
- **O quê:** como na proposta 0029: valida, resolve o fecho de refs, copia
  (sem `test/` e `.env*`), escreve Botofile reduzido, grava `.bundle/config`
  (`deployment`, `without`) e roda `bundle install` no destino por executor
  injetado. Erros: `--out` dentro da solution ou com arquivos, `path:` fora da
  solution, projeto `library`.
- **Testes:** fecho transitivo; exclusões; Botofile reduzido válido;
  `without`; erros.
- **Depende de:** 1 e 3. Mexe no `runner.rb`: rodar depois da 4.

### 7. `boto deploy`

- **Arquivos:** `commands/deploy.rb`, `commands/run.rb` (extrair o que for
  reusado), testes.
- **O quê:** escolhe o único projeto que roda processo; padrões de produção
  (`production`, `0.0.0.0`, `PORT` do ambiente, sem reload, graceful
  shutdown com `--shutdown-timeout` e `--drain-delay`) reusando o runtime do
  `boto run`.
- **Testes:** escolhe o projeto; erro com zero ou dois; padrões passados ao
  runtime (servidor substituído por dublê).
- **Depende de:** 6.

### 8. `boto check` (Gemfile e plugins)

- **Arquivos:** `commands/check.rb`, `support/plugin_gems.rb`, testes.
- **O quê:** acusa `Gemfile.projects` diferente do que o `boto bundle` geraria
  e plugin ligado num projeto cuja gem não está no Gemfile dele, das refs ou
  da raiz.
- **Testes:** desatualizado; plugin sem gem; gem numa ref passa; plugin do
  core passa.
- **Depende de:** 3.

### 9. `BOTO_PROJECT`

- **Arquivos:** `command.rb` (`env:` injetável, padrão `ENV`, e leitura do
  projeto padrão), `commands/run.rb`, `test.rb`, `check.rb`, `openapi.rb`,
  `db.rb`, `generate.rb`, `deploy.rb`, testes de cada um.
- **O quê:** como na proposta 0030: projeto padrão vindo da variável nos
  comandos listados; explícito vence; comandos da solution ignoram; no
  `generate`, o projeto deixa de ser posicional quando a variável existe;
  projeto inexistente dá erro claro.
- **Testes:** um por comando; explícito vence; `generate` sem o projeto.
- **Depende de:** 7 e 8 (mexe nos mesmos arquivos).

### 10. `boto console`

- **Arquivos:** `commands/console.rb`, registro no `runner.rb`, teste.
- **O quê:** carrega a solution (ou o projeto e suas refs) como o `boto run`,
  sem servidor, abre o IRB (injetável) e para os plugins ao sair; respeita
  `BOTO_ENV` e `BOTO_PROJECT`.
- **Testes:** solution inteira; projeto só com o fecho (outro namespace não
  existe); plugins param ao sair.
- **Depende de:** 9.

### 11. Scripts `bin/`

- **Arquivos:** `templates/solution/bin/{boto,setup,console,dev}`,
  `templates/project/bin/{boto,console}.erb`, `support/generator.rb`
  (arquivos de `bin/` com `0755`), `commands/new.rb`, `commands/add.rb`
  (copia `templates/project/` além do template), testes.
- **O quê:** os scripts da proposta 0030; `bin/setup` idempotente (não
  sobrescreve `.env`, migra se houver banco).
- **Testes:** gerados e executáveis; `bin/boto` do projeto com o nome;
  `bin/boto` da raiz roda um comando numa solution gerada (subprocesso);
  `bin/setup` copia só `.env` ausentes.
- **Depende de:** 5 e 10.

### 12. Documentação (feita por mim)

- `CLAUDE.md` (Gemfile por projeto no lugar de gemspec, estrutura de pastas
  com `bin/`, `Gemfile.projects` e Dockerfile, CLI), `README.md`,
  `AGENTS.md.erb`, `CHANGELOG.md`.
- **Depende de:** todas.

## Ordem

1. Em paralelo: 1, 2.
2. 3.
3. Em paralelo: 4, 8.
4. Em sequência: 6, 7, 5, 9, 10, 11 (compartilham `runner.rb`,
   `deploy.rb`, `run.rb`, `new.rb` e `add.rb`).
5. 12, suíte completa com e sem YJIT, ponta a ponta (`boto new` →
   `boto add webapi` → `bin/setup` → `bin/boto bundle` →
   `boto deploy prepare` → `boto deploy` respondendo `/health/live`;
   `apps/<p>/bin/boto test`) e `docker build` se houver Docker.
