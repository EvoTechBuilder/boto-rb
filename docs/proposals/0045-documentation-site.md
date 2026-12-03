# 0045: site de documentação com Jekyll

Status: aprovada

## Problema

O `README.md` tem 1554 linhas e 46 seções. Ele mistura três coisas:

- a apresentação (o que é o Boto, instalação, primeiro projeto);
- o guia (Botofile, endpoints, schemas, plugins, SSE, banco, deploy);
- a referência (CLI, opções de cada plugin, `app.streams`, variáveis de
  ambiente).

Quem chega pelo GitHub não acha o começo. Quem procura uma opção rola mais de
mil linhas. Cada feature nova empurra mais uma seção para o meio do arquivo.
Os READMEs das gems (`boto-rb-gateway`, `boto-rb-telemetry`,
`boto-rb-scalar`) repetem partes do README da raiz. O roadmap já prevê o site
de docs na Fase 4.

## Proposta

Um site estático gerado com **Jekyll** a partir de Markdown, numa pasta
`site/` do repositório. Ele é publicado no **GitHub Pages** por um workflow
próprio. O README encolhe para uma página de entrada que aponta para o site.

### O que o leitor vê

```
https://evotechbuilder.github.io/boto-rb/
├── /                         início: proposta de valor, instalação, 5 comandos
├── /getting-started/         tutorial: o primeiro app, do zero ao deploy (ver abaixo)
│   ├── installation/
│   ├── create-the-solution/
│   ├── first-api/
│   ├── models-and-database/
│   ├── endpoints-and-schemas/
│   ├── operations/
│   ├── testing/
│   ├── securing-the-api/
│   ├── frontend/
│   ├── gateway-and-monitor/
│   └── deploy/
├── /guide/
│   ├── solutions/            Botofile, estrutura de pastas, namespaces, isolamento, pastas livres, Gemfiles
│   ├── development/          bin/, dev container, .env
│   ├── endpoints/            rotas, verbos, params, versões da API
│   ├── schemas/
│   ├── uploads/
│   ├── operations/
│   ├── async/                concurrently, workers
│   ├── real-time/            server-sent events e pub/sub
│   ├── database/             configuração, models, repositórios, migrations
│   ├── errors/
│   ├── plugins/              config/plugins.rb, ambientes, .env, ordem
│   ├── authentication/
│   ├── middlewares/
│   ├── openapi/              :openapi, :swagger_ui, :scalar
│   ├── telemetry/            agente, monitor, frontend
│   ├── spa/                  template spa, cliente TypeScript
│   ├── running/              boto run, gateway, painel /_boto
│   ├── deploy/
│   ├── testing/
│   └── generators/           boto generate
├── /reference/
│   ├── cli/                  um bloco por comando, com todas as flags
│   ├── plugins/              tabela de cada plugin com todas as opções
│   ├── configuration/        config/app.rb (api_version, uploads, streams, middleware)
│   └── environment/          BOTO_* e PORT
└── /extending/               boto plugin new, templates como gems

https://evotechbuilder.github.io/boto-rb/pt-BR/   a mesma árvore, em português
```

A navegação fica à esquerda, com busca, bloco de código com cópia e modo
escuro. Os arquivos e as URLs usam nomes em inglês
(`site/guide/endpoints.md` com `permalink: /guide/endpoints/`), e a URL é a
mesma em todos os idiomas, fora o prefixo.

### Getting started: o tutorial do primeiro app

"Getting started" deixa de ser uma página e vira um grupo do menu, no
formato do guia "Getting Started with Rails". É um tutorial em capítulos
curtos que constrói um app de verdade do zero ao deploy. Cada capítulo
parte do estado em que o anterior terminou.

- **O app:** uma loja.
  - solution `store`;
  - library `catalog`, com o model de produto;
  - webapi `orders`, que referencia `catalog`;
  - spa `storefront`, que referencia `orders`;
  - um `gateway`.

  O app é pequeno, mas passa pelo diferencial do Boto: vários projetos,
  isolamento e referências.
- **Capítulos:**

  | # | Página | O leitor aprende |
  | --- | --- | --- |
  | 0 | Getting started (índice) | o que vai construir, pré-requisitos, quanto tempo leva |
  | 1 | Installation | Ruby, `gem install boto-rb-cli`, conferir a versão |
  | 2 | Create the solution | `boto new store`, `bin/setup`, o Botofile, as pastas |
  | 3 | Your first API | `boto add webapi orders`, `bin/dev`, `GET /`, `/openapi.json` |
  | 4 | Models and the database | `boto add library catalog`, `boto ref`, `boto g model`, `boto db migrate`, o isolamento na prática |
  | 5 | Endpoints and schemas | `boto g endpoint` (index, show, create), params, `returns`, erros 404 e 422 |
  | 6 | Business rules | `boto g operation`, `Result`, chamar a operation no endpoint |
  | 7 | Testing | os testes gerados, `boto test`, testar o endpoint chamando `call` |
  | 8 | Securing the API | `:auth` com bearer, `skip`, `:cors`, `:rate_limit` |
  | 9 | A frontend | `boto add spa storefront --refs orders`, o cliente TypeScript tipado, mudança de contrato quebrando o build |
  | 10 | Gateway and monitor | `boto add gateway`, tudo numa porta, o painel `/_boto`, `:telemetry` |
  | 11 | Deploy | o `Dockerfile` de cada serviço, `boto deploy prepare`, uma imagem por serviço |

- **Formato de cada capítulo:**
  - o que o leitor vai fazer (2 ou 3 linhas);
  - os passos, com o comando, o arquivo inteiro que ele cria ou muda (com
    o caminho no topo do bloco) e a saída esperada no terminal ou no
    `curl`;
  - uma caixa "O que aconteceu" explicando o conceito, com link para a
    página do guia;
  - "Próximo capítulo" no fim.
- **Código verdadeiro:** o tutorial é escrito executando cada passo numa
  pasta temporária com o CLI da `main`, copiando os arquivos e as saídas
  reais. O código final de cada capítulo é guardado em
  `site/_tutorial/<capitulo>/` (fora do build) para conferência, e uma task
  roda o tutorial inteiro de novo antes de fechar.
- **O que sai daqui:** dev container e scripts `bin/` vão para
  `guide/development`. Requisitos vão para o capítulo 1.

### Idiomas (i18n)

- **Inglês é o padrão**, na raiz do site. **Português (`pt-BR`)** fica em
  `/pt-BR/`. Outro idioma entra com uma linha no `_config.yml` e as
  páginas traduzidas.
- **Plugin `jekyll-polyglot`** (MIT, Jekyll 4): gera o site uma vez por
  idioma, troca os links internos para o prefixo do idioma e escreve as
  tags `hreflang`.
- **Uma página por idioma:**
  - `site/guide/endpoints.md` (`lang: en`) e
    `site/pt-BR/guide/endpoints.md` (`lang: pt-BR`);
  - as duas com o mesmo `permalink: /guide/endpoints/`.
- **Textos da interface** (menu, "Anterior/Próxima", "Nesta página",
  busca, avisos) ficam em `site/_data/i18n/en.yml` e `pt-BR.yml`. O
  título de cada página no menu vem do front matter da própria página.
- **Página sem tradução:** o polyglot publica a versão em inglês no
  prefixo, com um aviso "Esta página ainda não foi traduzida" no topo.
  Assim o link nunca dá 404.
- **Seletor de idioma** na barra do topo. Ele leva para a mesma página no
  outro idioma e grava a escolha só no navegador. Não há redirecionamento
  automático pelo `Accept-Language`, porque o site é estático e o GitHub
  Pages não negocia idioma.
- **Busca por idioma:** cada build gera o seu `search-data.json`, e a
  busca só mostra as páginas do idioma aberto.
- **Ordem do conteúdo:**
  - o texto de hoje (o README, em português) vira a versão `pt-BR`;
  - a versão em inglês é traduzida dela na mesma task;
  - daí em diante, o inglês é a fonte, e uma mudança de feature atualiza
    os dois idiomas no mesmo commit.
- **README e READMEs das gems** em inglês, com um link para o site em
  português.
- **Risco a provar na task 1 do plano:** o `just-the-docs` monta o menu e o
  índice de busca a partir de `site.pages`. Falta confirmar que, com o
  polyglot, cada idioma recebe só as próprias páginas. Se não receber, o
  plano B é filtrar por `page.lang` num `_includes/nav.html`
  sobrescrito.

### Estrutura no repositório

```
site/
├── Gemfile               # jekyll ~> 4.4, just-the-docs, jekyll-polyglot, html-proofer (grupo test)
├── Gemfile.lock
├── _config.yml           # título, baseurl /boto-rb, tema, busca, navegação, logo, languages: [en, pt-BR]
├── _data/i18n/           # en.yml e pt-BR.yml: textos da interface
├── _includes/            # toc.html (coluna "Nesta página"), pager.html, footer_custom.html
├── _layouts/home.html    # página inicial (hero, cards, Botofile), herda o default do tema
├── _sass/                # color_schemes/boto.scss e boto-dark.scss, custom/custom.scss
├── assets/               # boto-logo.svg e boto-logo-dark.svg, movidos de docs/assets/ (o README aponta para cá)
├── index.md
├── getting-started/      # index.md e um arquivo por capítulo (installation.md, create-the-solution.md...)
├── _tutorial/            # código final de cada capítulo, para conferência; fora do build
├── guide/*.md
├── reference/*.md
├── extending.md
└── pt-BR/                # a mesma árvore em português (index.md, guide/, reference/...)
```

- **Tema `just-the-docs`** (gem, MIT). Ele traz navegação lateral por
  `nav_order`/`parent`, busca local em JavaScript, sem serviço externo,
  modo escuro, botão de cópia e callouts. O que é do Boto fica na seção
  Design, abaixo.
- **`site/` com Gemfile próprio**, fora do `Gemfile` da raiz. O Jekyll não
  entra no bundle das gems nem na CI das gems, e uma versão de dependência
  do site não trava uma gem do Boto.
- **`docs/` continua** com `proposals/`, `plans/` e `design/`.
  Isso é documentação interna, não vai para o site.

### Design

Mockup em [`docs/design/docs-site.html`](../design/docs-site.html), que
mostra, em inglês, o início, uma página do guia (Endpoints), uma da
referência (CLI), a busca, o seletor de idioma, o aviso de página sem
tradução, o modo escuro e o celular.

- **Cores:** o vermelho do logo (`#cc342d`, hover `#e0473f`) para links,
  item ativo do menu, botão principal e marcador do sumário. O resto é
  neutro. O modo escuro tem a própria paleta (link `#ff7a72`), e o botão ◐
  alterna, com o padrão vindo do sistema.
- **Tipografia:** a mesma do logo e do painel `/_boto` (Avenir Next e as
  fontes do sistema; `ui-monospace` no código), sem fonte web.
- **Layout:**
  - menu lateral com os grupos Guia, Referência e Mais;
  - barra de topo com busca (⌘K), Changelog, seletor de idioma (EN /
    PT-BR), GitHub e o botão de tema;
  - numa página sem tradução, o aviso amarelo acima da trilha;
  - conteúdo com até 760 px de largura e a coluna "Nesta página" à
    direita, que some abaixo de 1100 px;
  - no celular, o menu vira gaveta.
- **Página:** trilha (Guia / Endpoints), título, um parágrafo de abertura
  maior e, no fim, "Anterior/Próxima" e "Editar esta página no GitHub".
- **Código:** bloco com o caminho do arquivo no topo (`apps/pedidos/...`),
  que no Markdown vira `{: data-file="..." }`, e botão Copiar no hover.
- **Callouts:** Nota (azul) e Atenção (amarelo).
- **Referência:** uma tabela de flags por comando ou opção (Flag, Padrão,
  Descrição).
- **Tutorial:** o menu mostra os capítulos numerados no grupo "Getting
  started". A página tem "Capítulo 3 de 11" com barra de progresso, a
  caixa "O que aconteceu" e a saída esperada do terminal num bloco
  próprio.
- **Início:** logo e uma frase, os botões "Build your first app" (abre o tutorial) e "Read the guide", o
  bloco de instalação, seis cards (solutions, async, schemas e OpenAPI,
  segurança, tempo real, monitor) e o Botofile de exemplo.

### Publicação

`.github/workflows/docs.yml`:

- **Gatilho:** push na `main` com mudança em `site/**` ou no próprio
  workflow, e `workflow_dispatch`.
- **Jobs:**
  - `build`: Ruby 4.0 com `bundler-cache`, que roda
    `bundle exec jekyll build` em `site/` e, em seguida,
    `bundle exec htmlproofer _site --disable-external`, que acha links
    internos quebrados e âncoras que não existem;
  - `deploy`: `actions/upload-pages-artifact` e `actions/deploy-pages`.
    Ele precisa que o Pages esteja ligado em "GitHub Actions" nas
    configurações do repositório (passo manual, do dono).
- **Pull request** que mexe em `site/**`: só o `build`, que falha com link
  quebrado.

### README depois

Cerca de 80 linhas:

- logo, badges, uma frase;
- o bloco de instalação com 5 comandos;
- "Por que o Boto", em 5 tópicos;
- links para o site (Getting started, Guide, CLI reference) e para o
  `CHANGELOG.md`;
- Gems (tabela curta), Contribuindo e Licença.

O README de cada gem fica com instalação, um exemplo e o link para a página
do site, sem repetir as opções.

### Fluxo de manutenção

- A feature nova atualiza a página do guia ou da referência em `site/`, não
  mais o README. A skill `implement-feature` (passo Fechar) e a
  `sync-claude-context` passam a citar `site/` no lugar do README.
- Uma rule nova, `.claude/rules/docs-site.md` (`paths: site/**`), define:
  - o front matter obrigatório (`title`, `parent`, `nav_order`, `permalink`);
  - os slugs em inglês e o mesmo `permalink` em todos os idiomas;
  - a mudança de conteúdo atualiza `en` e `pt-BR` no mesmo commit;
  - os exemplos com o código real;
  - nada de .NET.

## Fase do roadmap

Fase 4 ("site de docs, exemplos e beta"). Esta proposta entrega o site, e os
exemplos (`examples/`) ficam para outra proposta.

## Performance

Nada muda no Boto. O build do site leva segundos. A busca usa um índice JSON
gerado no build e lido pelo navegador.

## Segurança

- O workflow de deploy tem `permissions: pages: write, id-token: write`
  só no job `deploy`; o `build` fica com `contents: read`.
- Site estático, sem formulário nem script de terceiros, sem CDN (o tema
  serve os próprios arquivos).
- Nenhum segredo novo.

## Compatibilidade

Nenhuma mudança de API nem de gem, então não há mudança de semver. O
CHANGELOG ganha uma linha em `Added`: "documentation site". As âncoras
antigas do README (`README.md#plugins`) deixam de existir, e o README novo
aponta para as páginas.

## Testes planejados

- `jekyll build` sem warning (`--strict_front_matter`).
- `htmlproofer --disable-external`: zero links ou âncoras internas
  quebradas.
- Um script `site/script/check_coverage.rb`, rodado no `build`, que confere
  que todo `boto <comando>` registrado no CLI aparece em
  `reference/cli.md`, e que todo plugin registrado aparece em
  `reference/plugins.md`. Sem ele, a referência envelhece calada. O script
  lê a lista de comandos do código e não carrega o Boto inteiro.
- Um script `site/script/check_translations.rb` lista as páginas em inglês
  sem par em `pt-BR/` e as que mudaram depois da tradução (pela data do
  último commit de cada uma). Ele só avisa, sem falhar o build.
- `htmlproofer` também na árvore `/pt-BR/`, para pegar links que perderam o
  prefixo.
- Conferência manual, antes de fechar, de que todo trecho do README antigo
  foi para alguma página. O plano traz a tabela seção → página.

## Alternativas descartadas

- **i18n à mão (pasta por idioma, sem plugin):** exige reescrever o menu,
  a busca e o `hreflang` do tema; o polyglot já faz isso.
- **Tradução automática no build:** texto técnico mal traduzido é pior que
  a página em inglês com aviso.

- **Changelog como página do site:** o Jekyll não lê fora de `site/`, e
  copiar o arquivo no build criaria uma segunda cópia; o menu do site
  aponta para o `CHANGELOG.md` no GitHub.

- **Docs no README dividido em vários `.md` no GitHub:** sem busca nem
  navegação, e o leitor continua no GitHub.
- **YARD:** é bom para a API das classes, mas não para um guia. Pode vir
  depois, ao lado do site.
- **Docusaurus, VitePress ou MkDocs:** trazem Node ou Python para um projeto
  que é Ruby. O Jekyll é Ruby e é o padrão do GitHub Pages.
- **Gem `github-pages` (build nativo do Pages):** prende o Jekyll 3.10 e
  plugins antigos. O build por Actions usa o Jekyll 4 e o tema por gem.
- **Site num repositório separado:** a doc se separa do código e do PR que a
  muda.
- **Site em `docs/`:** misturaria propostas e planos internos com a doc
  pública, ou exigiria um `exclude` grande.
- **Docs versionadas por release:** custo alto antes da 1.0; o site
  descreve a `main`.
