# Plano: site de documentação

Status: concluído

Proposta aprovada: [0045](../proposals/0045-documentation-site.md). Design:
[`docs/design/docs-site.html`](../design/docs-site.html).

## Objetivo

Um site Jekyll em `site/` com o tema `just-the-docs` e o plugin
`jekyll-polyglot`, em inglês (raiz) e português (`/pt-BR/`), publicado no
GitHub Pages por `.github/workflows/docs.yml`. O conteúdo de hoje do
`README.md` vai para as páginas, e o README encolhe para uma entrada em
inglês.

## Fora de escopo

- docs versionadas por release;
- domínio próprio;
- YARD;
- `examples/`;
- tradução automática;
- redirecionamento pelo `Accept-Language`;
- outros idiomas além de `en` e `pt-BR`.

## Regras para todas as tasks

- **Nomes:** arquivos, pastas e `permalink` em inglês. Uma página em inglês
  (`site/guide/x.md`, `lang: en`) e a par em português
  (`site/pt-BR/guide/x.md`, `lang: pt-BR`) têm o mesmo `permalink`.
- **Front matter obrigatório:** `title`, `lang`, `permalink`, `nav_order`
  e, no guia e na referência, `parent` (`Guide` ou `Reference`).
- **Conteúdo:**
  - os exemplos são copiados do README ou do código, nunca inventados;
  - uma opção ou flag que o texto cita precisa existir no código (`grep`
    antes de escrever);
  - nada de .NET.
- **Português:** o texto do README é movido quase como está. Só mudam os
  títulos, os links internos (agora para `/guide/...`) e as frases que
  diziam "abaixo" ou "acima".
- **Inglês:** tradução fiel do texto pt-BR da mesma página, sem acrescentar
  nem cortar conteúdo, e com o código idêntico.
- **Comando de prova** (de `site/`, com `timeout 300`):
  ```sh
  bundle exec jekyll build --strict_front_matter
  LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 bundle exec htmlproofer _site \
    --disable-external --allow-hash-href --swap-urls '^/boto-rb:'
  ```
  Ele precisa terminar sem warning e sem link quebrado. Sem o locale UTF-8,
  o htmlproofer confere 0 links e diz que passou.
- **Título:** toda página começa com `# <title>` logo depois do front
  matter; o tema não escreve o `h1`.
- **`parent` casa pelo título do pai:** uma página filha em pt-BR usa
  `parent: Guia` (ou `Referência`, `Primeiros passos`). O `layout: default`
  vem do `defaults` do `_config.yml`.
- **Limites para os subagentes:** sem `git reset`, `git stash` ou
  `git checkout`, e sem commit. Nada roda em segundo plano.

## Tasks

### 1. Esqueleto e prova do polyglot com o just-the-docs

- **Objetivo:** confirmar o risco da proposta. Com duas páginas por idioma,
  o menu e o `search-data.json` de cada idioma devem ter só as páginas
  daquele idioma, e a página sem tradução deve sair no prefixo com o texto
  em inglês.
- **Arquivos:**
  - `site/Gemfile` e `site/Gemfile.lock`: `jekyll ~> 4.4`, `just-the-docs`,
    `jekyll-polyglot` e, no grupo `test`, `html-proofer`;
  - `site/_config.yml`: `baseurl: /boto-rb`, `languages: ["en", "pt-BR"]`,
    `default_lang: "en"`, `exclude_from_localization: ["assets"]`,
    `search_enabled: true`;
  - `site/index.md` e `site/pt-BR/index.md`;
  - `site/guide/index.md` (página pai `Guide`) e `site/guide/endpoints.md`,
    só em inglês;
  - `.gitignore`: `site/_site/` e `site/.jekyll-cache/`.
- **Testes:**
  - o comando de prova passa;
  - `_site/pt-BR/guide/endpoints/index.html` existe;
  - o menu de `_site/index.html` não tem link para `/pt-BR/`, e o de
    `_site/pt-BR/index.html` aponta para `/boto-rb/pt-BR/...`;
  - `_site/assets/js/search-data.json` e o `_site/pt-BR/...`
    correspondente têm só os títulos do idioma.
- **Se falhar:** sobrescrever `_includes/nav.html` (e o gerador do
  `search-data.json`) filtrando por `page.lang == site.active_lang`, e
  registrar o desvio no fim deste plano.
- **Dependências:** nenhuma.

### 2. Tema: cores, tipografia, código e início

- **Objetivo:** aplicar o design ao tema.
- **Arquivos:**
  - `site/_sass/color_schemes/boto.scss` e `boto-dark.scss`, com as cores
    do mockup;
  - `site/_sass/custom/custom.scss`: tipografia, bloco de código com
    `data-file` e callouts Nota e Atenção (`{: .note }`, `{: .warning }`);
  - `site/_includes/head_custom.html`: alternância de tema com o padrão do
    sistema e escolha guardada em `localStorage`, dentro de `try/catch`;
  - `site/_layouts/home.html` e `site/_includes/home/*.html`: hero, cards e
    Botofile;
  - mover `docs/assets/boto-logo*.svg` para `site/assets/` (`git mv`) e
    atualizar o `src` no `README.md`.
- **Testes:** o comando de prova passa. Conferência visual, por mim e não
  pelo subagente, contra o mockup no claro, no escuro e a 375 px.
- **Dependências:** 1.

### 3. Peças de i18n e navegação

- **Objetivo:** os componentes que o tema não dá.
- **Arquivos:**
  - `site/_data/i18n/en.yml` e `pt-BR.yml`, com todos os textos fixos;
  - `site/_includes/lang_switcher.html`, no topo, que leva para a mesma
    `permalink` no outro idioma;
  - `site/_includes/untranslated.html`: o aviso quando
    `page.lang != site.active_lang`;
  - `site/_includes/toc.html` ("On this page");
  - `site/_includes/pager.html` (Anterior/Próxima pela `nav_order`);
  - `site/_includes/footer_custom.html` ("Edit this page on GitHub", com o
    caminho do arquivo do idioma);
  - os pontos de entrada do tema que os incluem (`_includes/header_custom.html`
    e o layout `default` sobrescrito só se não houver gancho).
- **Testes:**
  - o comando de prova passa;
  - em `_site/pt-BR/guide/endpoints/index.html`, o aviso aparece;
  - em `_site/guide/endpoints/index.html`, não aparece;
  - o seletor aponta para `/boto-rb/pt-BR/guide/endpoints/` e de volta.
- **Dependências:** 1. Pode rodar junto com a 2, já que não há arquivo em
  comum.

### 4. Workflow de publicação

- **Objetivo:** build em PR e push, deploy no Pages a partir da `main`.
- **Arquivos:** `.github/workflows/docs.yml`:
  - **gatilhos:** push na `main` e PR com `paths: site/**` e o próprio
    workflow, mais `workflow_dispatch`;
  - **job `build`:** `ruby/setup-ruby` com `working-directory: site` e
    `bundler-cache`, o comando de prova, os dois scripts da task 13 e o
    `actions/upload-pages-artifact`, este só fora de PR;
  - **job `deploy`:** `needs: build`, só na `main`, com
    `permissions: pages: write, id-token: write` e
    `environment: github-pages`, roda o `actions/deploy-pages`;
  - **no topo:** `permissions: contents: read` e `concurrency` por ref.
- **Testes:** `actionlint`, se estiver instalado. Senão, confiro na revisão
  e no primeiro push.
- **Dependências:** 1.

### 5. Conteúdo pt-BR: início e ambiente de desenvolvimento

- **README → página:**
  - linhas 23–40 e "Por que o Boto" (87) vão para `pt-BR/index.md`, no
    layout `home`;
  - "Dev container" e "Scripts `bin/`" (127–173) vão para
    `pt-BR/guide/development.md`;
  - "Requisitos" e "Primeiros passos" (103–126) ficam para o tutorial
    (task 5a).
- **Dependências:** 2 e 3.

### 5a. Tutorial: rodar o app de verdade (capítulos 1 a 6)

- **Objetivo:** executar os capítulos 1 a 6 da proposta (seção "Getting
  started") numa pasta temporária, com o CLI da `main`
  (`ruby -Igems/boto-rb-cli/lib gems/boto-rb-cli/exe/boto` ou o `bin/boto`
  da solution gerada).
- **Arquivos:**
  - `site/_tutorial/<NN-capitulo>/`, com os arquivos que o leitor cria ou
    muda em cada capítulo, copiados da pasta temporária;
  - `site/_tutorial/<NN-capitulo>/output.txt`, com a saída real de cada
    comando e de cada `curl`;
  - `site/_tutorial/README.md`, com os comandos exatos, para repetir.
- **Testes:**
  - o `boto test` da solution passa no fim do capítulo 6;
  - um comando que falhe ou se comporte diferente do esperado é registrado
    no relatório, sem contornar no texto. Eu decido se vira correção no
    Boto ou mudança no tutorial.
- **Dependências:** nenhuma; pode começar junto com a task 1.

### 5b. Tutorial: rodar o app de verdade (capítulos 7 a 11)

- **Objetivo:** continuar a solution da 5a: testes, `:auth`, o spa
  `storefront` (com `npm install` e `npm run build`), o gateway e o
  `boto deploy prepare`. O `docker build` de um serviço roda só se o
  Docker estiver disponível; se não estiver, registro isso.
- **Arquivos e testes:** os mesmos da 5a. O build do spa precisa passar
  depois do `boto client`.
- **Dependências:** 5a.

### 5c. Tutorial: texto pt-BR

- **Objetivo:** escrever `site/pt-BR/getting-started/index.md` e um arquivo
  por capítulo, no formato da proposta: o que vai fazer, os passos com o
  arquivo e a saída esperada, a caixa "O que aconteceu" com link para o
  guia e o próximo capítulo.
- **Regra:** todo bloco de código e de saída vem de `site/_tutorial/`, sem
  inventar nada. `_tutorial` fica no `exclude` do `_config.yml`.
- **Dependências:** 2, 3 e 5b.

### 6. Conteúdo pt-BR: solutions, endpoints e dados de entrada

| Seção do README (linha) | Página |
| --- | --- |
| Conceitos, Botofile, Estrutura de pastas, Namespaces e isolamento, Organizando o projeto, Gems de cada projeto (174–328) | `pt-BR/guide/solutions.md` |
| Endpoints, Versões da API (329–414) | `pt-BR/guide/endpoints.md` |
| Schemas (415) | `pt-BR/guide/schemas.md` |
| Upload de arquivos (435) | `pt-BR/guide/uploads.md` |
| Operations (489) | `pt-BR/guide/operations.md` |
| Async e concorrência (540) | `pt-BR/guide/async.md` |
| Tempo real (585) | `pt-BR/guide/real-time.md` |

- **Dependências:** 2 e 3.

### 7. Conteúdo pt-BR: dados, erros e plugins

| Seção do README (linha) | Página |
| --- | --- |
| Banco de dados e subseções, até Gerando (655–828) | `pt-BR/guide/database.md` |
| Erros (829) | `pt-BR/guide/errors.md` |
| Plugins, Configuração por ambiente, `.env`, Ordem de execução (852–1009, sem a tabela de 972) | `pt-BR/guide/plugins.md` |
| Autenticação (1010) | `pt-BR/guide/authentication.md` |
| Middlewares (1104) | `pt-BR/guide/middlewares.md` |
| OpenAPI e Swagger UI (1158), mais `gems/boto-rb-scalar/README.md` | `pt-BR/guide/openapi.md` |
| Telemetria (1183), mais `gems/boto-rb-telemetry/README.md` | `pt-BR/guide/telemetry.md` |

- **Dependências:** 2 e 3.

### 8. Conteúdo pt-BR: rodar, publicar e estender

| Seção do README (linha) | Página |
| --- | --- |
| Rodando a solution, Gateway e painel (1253–1330), mais `gems/boto-rb-gateway/README.md` | `pt-BR/guide/running.md` |
| O template spa e o cliente TypeScript (hoje espalhados; juntar o que o README e o CLAUDE.md descrevem) | `pt-BR/guide/spa.md` |
| Deploy (1331) | `pt-BR/guide/deploy.md` |
| Gerando código (1381) | `pt-BR/guide/generators.md` |
| Testes (1413) | `pt-BR/guide/testing.md` |
| Estendendo o Boto (1475) | `pt-BR/extending.md` |

- **Dependências:** 2 e 3.

### 9. Conteúdo pt-BR: referência

| Origem | Página |
| --- | --- |
| Referência do CLI (1447) e a ajuda de cada comando em `gems/boto-rb-cli/lib/boto/cli/commands/` | `pt-BR/reference/cli.md`: uma seção por comando, com tabela Flag, Padrão e Descrição |
| Plugins disponíveis (972) e o `configure`/`initialize` de cada plugin | `pt-BR/reference/plugins.md`: uma seção por plugin, com todas as opções |
| `Boto.configure` em `gems/boto-rb/lib/boto/configuration*` | `pt-BR/reference/configuration.md` |
| `grep -rhoE "BOTO_[A-Z_]+" gems/*/lib` e `PORT` | `pt-BR/reference/environment.md` |

- **Dependências:** 2 e 3.

### 10. Tradução para o inglês: início, tutorial e task 6

- **Objetivo:** traduzir as páginas das tasks 5, 5c e 6 para o inglês, nos
  mesmos caminhos sem o prefixo `pt-BR/`.
- **Dependências:** 5, 5c e 6.

### 11. Tradução para o inglês: tasks 7 e 8

- **Dependências:** 7 e 8.

### 12. Tradução para o inglês: referência

- **Dependências:** 9.

### 13. Scripts de conferência

- **Objetivo:** dois scripts, sem carregar o Boto, com testes Minitest em
  `site/test/`:
  - `site/script/check_coverage.rb`: lê os comandos registrados em
    `gems/boto-rb-cli/lib/boto/cli/commands/` e os nomes de plugin
    registrados (`register`/`plugin_name`, a confirmar com `grep`) e falha
    se algum não aparecer como título em `reference/cli.md` ou
    `reference/plugins.md`;
  - `site/script/check_translations.rb`: lista as páginas `en` sem par em
    `pt-BR/` e as que têm commit mais novo que o da par
    (`git log -1 --format=%ct`). Só avisa (saída 0).
- **Testes:** `site/test/check_coverage_test.rb` e
  `check_translations_test.rb`, com pastas temporárias. Comando:
  `cd site && bundle exec ruby -Itest -e 'Dir["test/*_test.rb"].each { require_relative _1 }'`.
- **Dependências:** 1. Pode rodar junto com as tasks de conteúdo.

### 14a. Tutorial: segunda execução

- **Objetivo:** seguir o tutorial em inglês do começo ao fim, numa pasta
  nova, copiando só o que as páginas mandam. Isso pega um passo que falta
  ou um arquivo que a página mostra diferente.
- **Testes:** o `boto test` e o build do spa passam, e cada diferença
  achada é corrigida nas duas línguas.
- **Dependências:** 10.

### 14. README e READMEs das gems

- **Objetivo:**
  - `README.md` em inglês, com cerca de 80 linhas: logo, badges, frase,
    instalação, "Why Boto", links para o site (inglês e português), tabela
    de gems, Contributing e License;
  - `gems/boto-rb-gateway/README.md`, `boto-rb-telemetry` e `boto-rb-scalar`
    ficam com instalação, um exemplo e o link para a página do site.
- **Testes:**
  - todo link do README aponta para uma página que o `_site` gerou (script
    pontual na revisão);
  - a tabela de seção para página desta plano está toda coberta.
- **Dependências:** 10, 11 e 12.

### 15. Regras do Claude e fechamento

- **Arquivos:**
  - `.claude/rules/docs-site.md` (`paths: site/**`), com as regras do topo
    deste plano;
  - `.claude/skills/implement-feature/SKILL.md` (passo Fechar: atualizar
    `site/` nos dois idiomas no lugar do README);
  - `.claude/skills/sync-claude-context/SKILL.md`;
  - `CHANGELOG.md` (`Added`: documentation site);
  - proposta e plano marcados como implementada e concluído;
  - a skill `sync-claude-context`, que inclui `site/` na estrutura do
    repositório e a Fase 4 no Roadmap.
- **Passo manual do dono, a pedir no fim:** Settings > Pages > Source:
  GitHub Actions.
- **Dependências:** todas.

## Ordem de execução

```
5a ─ 5b ──────────────┐
1 ─┬─ 2 ─┐              │
   ├─ 3 ─┼─ 5, 5c, 6, 7, 8, 9 (em paralelo) ─ 10, 11, 12 ─ 14a ─ 14 ─ 15
   ├─ 4  │
   └─ 13 ┘
```

As tasks 5a e 5b rodam o app e não mexem no site, então começam junto com a
task 1.

A task 1 roda sozinha e decide o resto. As tasks 5 a 9 escrevem arquivos
diferentes e rodam em paralelo, assim como as 10 a 12. Um commit por task.

## Resultado das tasks

- **Task 1 (2026-12-03):** o polyglot funciona com o `just-the-docs` para o
  menu e para a página sem tradução. A busca precisou de um gerador próprio,
  `site/search/search-data.json`, que filtra por `site.active_lang`. Ele
  fica fora de `assets/`, porque o `exclude_from_localization` o tiraria do
  build pt-BR.
  - **Ajustes no `_config.yml`:**
    - `disable_disk_cache`, porque o cache em disco correu entre os builds
      de cada idioma (`Errno::EINVAL`);
    - os avisos de Sass do tema silenciados;
    - o `layout: default` por `defaults`.
  - **Ficam para a task 3:**
    - o `<html lang>` sai `en-US` em pt-BR, porque o `head` do tema lê
      `site.lang`;
    - não há `hreflang`;
    - a página sem tradução não entra no menu pt-BR.
  - **Versões:** jekyll 4.4.1, just-the-docs 0.12.0, jekyll-polyglot
    1.14.0 e html-proofer 5.2.3.
- **Task 13 (2026-12-03):** os scripts leem o nome de cada comando pela
  classe `< Command` e o de cada plugin por `def self.plugin_name` ou pela
  classe em snake_case. São 16 comandos e 12 plugins.
- **Task 5a (2026-12-03):** os capítulos 1 a 6 rodaram com a `main`, mas o
  capítulo 4 esbarrou em lacunas do Boto:
  - numa library, o `boto g model` gera repository e migration que não
    funcionam, e o `boto db` ignora a library sem aviso;
  - `x:references` não acha um model de projeto referenciado;
  - `boto g migration` não aceita campos;
  - a linha do `bin/dev` só aparece ao encerrar quando a saída vai para um
    arquivo.

  **Decisões do usuário:**
  - corrigir o Boto antes do tutorial, com uma proposta própria; as tasks
    5b e 5c esperam por ela, e a 5a roda de novo depois;
  - a webapi do tutorial passa de `orders` para `sales`, para não gerar
    `Orders::Orders::Index`.
- **Proposta 0046 (2026-12-03):** implementada antes da 5a rodar de novo,
  com três correções que o tutorial achou depois (`belongs_to` para model de
  ref acha o repository do projeto, também depois de um reload; o `boto add`
  não duplica a gem de template que a raiz declara; o `deploy prepare` deixa
  os bancos SQLite de fora).
- **Task 14a (2026-12-03):** o tutorial em inglês, seguido do zero com as
  gems do repositório, passou nos 11 capítulos sem correção nas páginas. Só
  diferenças de ambiente: o `bin/setup` instalou gems num `GEM_HOME` vazio,
  o aviso `IO::Buffer is experimental` do Ruby 4.0 no `bin/dev`, e uma
  contagem de testes uma unidade menor dos capítulos 5 a 8 (depende dos
  testes que o leitor escreve).
