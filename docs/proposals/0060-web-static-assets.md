# 0060: arquivos estáticos do projeto web (`src/assets/`)

Status: aprovada

## Problema

Um projeto web não consegue servir uma imagem. O `boto-rb-web` serve em
`/boto-web/` só o runtime, os módulos dos componentes, o CSS do projeto
(`src/assets/application.css`) e os hooks (`src/assets/hooks/*.js`). Um logo,
o ícone da aba ou uma fonte em `src/assets/` não tem URL. Hoje a saída é
embutir o arquivo em base64 no template ou no CSS, que pesa em toda página
e não fica em cache. O `storefront` dos exemplos (proposta 0056) precisa do
logo do Boto.

## API pública

O arquivo vai em `src/assets/`, ao lado do CSS:

```
apps/storefront/src/assets/
├── application.css
├── boto-logo.svg
├── boto-logo-dark.svg
├── boto-mark.png
└── hooks/
```

O template pede o caminho com `asset_path`:

```erb
<%# apps/storefront/src/views/_layouts/application.html.erb %>
<head>
<meta charset="utf-8">
<title><%= title %></title>
<link rel="icon" type="image/png" href="<%= asset_path("boto-mark.png") %>">
<%== boto_head %>
</head>
<body>
<header>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="<%= asset_path("boto-logo-dark.svg") %>">
    <img src="<%= asset_path("boto-logo.svg") %>" alt="Boto" height="40">
  </picture>
</header>
<%== yield %>
</body>
```

```html
<!-- o que sai, sob um gateway em /storefront -->
<img src="/storefront/boto-web/assets/boto-logo.svg?v=3f9a1c2e" alt="Boto" height="40">
```

O CSS do projeto usa o caminho relativo, que o navegador resolve a partir de
`/boto-web/application.css`:

```css
.hero { background-image: url("assets/boto-mark.png"); }
```

Assinatura, no contexto dos layouts (`Boto::Web::Layouts::Context`):

```ruby
asset_path(name) # => String: "<script_name>/boto-web/assets/<name>?v=<digest>"
```

Comportamento:

- **Rota:** `GET /boto-web/assets/:name` (e `HEAD`), com o `script_name` do
  app, então funciona sob o gateway.
- **Quais arquivos:** os do primeiro nível de `src/assets/` (fora o
  `application.css`, que já tem rota), com nome de letras minúsculas,
  dígitos, `_` e `-` e uma das extensões `svg`, `png`, `jpg`, `jpeg`, `gif`,
  `webp`, `avif`, `ico` e `woff2`. Subpastas não são servidas (`hooks/`
  segue com a rota própria).
- **Cache:** o `?v=` é o começo do SHA-256 do conteúdo. Com o `v` certo, a
  resposta leva `Cache-Control: public, max-age=31536000, immutable`; sem
  ele ou com outro, `no-cache`. Mudou o arquivo, muda o `v`, e o navegador
  busca de novo.
- **Arquivo que falta:** `asset_path("nao-existe.png")` levanta
  `Boto::Web::MissingAssetError` com o nome e a pasta. Em development e test
  isso aparece na hora; `boto check` acusa o nome literal que não existe.
- **Só no layout:** o layout é o único template que conhece o request (o
  `SCRIPT_NAME` do gateway, como o `boto_head`); a view e o componente não
  têm o request (proposta 0058). Num template de view ou componente, a
  imagem vai pelo CSS (`url("assets/...")`) ou por um caminho que a view
  recebe do endpoint. Um `asset_path` fora do layout é método desconhecido.

## Estrutura

Gem `boto-rb-web`:

- `Boto::Web::ProjectAssets` (`lib/boto/web/project_assets.rb`): lê os
  arquivos aceitos de `src/assets/` no boot, guarda conteúdo, tipo e digest,
  e responde à rota; com `reload:` (development) relê o arquivo cujo `mtime`
  mudou e acha arquivo novo, como o `StaticFile` faz com o CSS.
- `Boto::Web::AppExtension`: registra `GET /boto-web/assets/:name` e o
  rótulo da rota (telemetria).
- `Boto::Web::Layouts::Context#asset_path` (o `Runtime` monta o
  `ProjectAssets` e o `PageDocument` passa o `SCRIPT_NAME`) e
  `Boto::Web::MissingAssetError`.
- `boto-rb-cli`: `boto check` avisa sobre arquivo de `src/assets/` com
  extensão que não é servida e falha com `asset_path` de um nome literal que
  não existe (`warnings/` e o `view_layer` atual como modelo).
- Site, nas duas línguas: a seção de estilos do guia de views ganha
  "Imagens e fontes", e a referência do template web ganha o `asset_path`.

## Fase do roadmap

2.x, antes da task 1 do plano dos exemplos (proposta 0056), que depende
dela para o logo do `storefront`.

## Performance

- **No boot:** lê os arquivos aceitos e calcula o digest uma vez. Um
  arquivo acima de 2 MiB para o boot, com o nome: arquivo grande não deve
  morar na memória de cada worker.
- **Por request:** a rota devolve o corpo já em memória, sem disco. O
  `asset_path` é uma busca num Hash montado no boot. Sem arquivos em
  `src/assets/`, nada muda.

## Segurança

- **Caminho fechado:** o nome só aceita `[a-z0-9_-]+\.<extensão aceita>`,
  sem barra nem ponto extra; nada fora de `src/assets/` é lido, e um nome
  codificado nunca chega ao disco.
- **Só o que foi aceito:** extensões fora da lista dão 404, então um `.rb`,
  `.env` ou `.key` que caia na pasta nunca é servido.
- **SVG:** um SVG aberto direto no navegador roda script na origem do app.
  A resposta de um `.svg` leva `Content-Security-Policy: default-src 'none';
  style-src 'unsafe-inline'; sandbox`, que corta script e requests, além de
  `X-Content-Type-Options: nosniff` em todos os tipos.
- **Tipo pela extensão:** o `content-type` vem de uma tabela fixa, nunca do
  conteúdo; com o `nosniff`, o navegador não troca o tipo.
- **Não é upload:** a pasta tem só arquivos do projeto, versionados. Arquivo
  enviado por usuário fica para a futura `boto-rb-storage`.

## Compatibilidade

Só acrescenta, então entra numa versão minor. Um arquivo que já estava em
`src/assets/` com extensão aceita passa a ter URL; antes ele não era servido.
No CHANGELOG, em `Added`: "Projetos web servem imagens, ícones e fontes de
`src/assets/` em `/boto-web/assets/`, com `asset_path` e cache pelo
conteúdo".

## Testes planejados

- `ProjectAssets`: aceita os tipos da lista, ignora subpastas e o
  `application.css`, recusa nome com ponto, barra ou extensão fora da
  lista, para o boot com arquivo acima de 2 MiB.
- Rota: 200 com o tipo certo e `nosniff`; `immutable` com o `v` certo e
  `no-cache` sem ele; 404 para nome fora do padrão; CSP do SVG; `HEAD`.
- Reload em development: arquivo alterado muda o digest; arquivo novo
  passa a ser servido.
- `asset_path`: no layout, com o `script_name` do gateway;
  `MissingAssetError` com nome inexistente.
- `boto check`: aviso de extensão não servida; falha com nome literal
  inexistente.
- Integração: um layout com `asset_path` responde a página e a imagem.

## Alternativas descartadas

- **Embutir em base64 no template ou no CSS:** pesa em toda página, sem
  cache próprio, e polui o template.
- **Servir `src/assets/` inteiro, sem lista de extensões:** um arquivo que
  não devia ser público cairia na rede.
- **Digest no nome (`boto-logo-3f9a1c2e.svg`):** exige reescrever o nome em
  todo lugar que o cita, inclusive no CSS; o `?v=` muda só a URL que o
  `asset_path` gera.
- **Pasta `public/` na raiz do projeto, como no spa:** seria uma segunda
  pasta de assets num projeto web, que já tem `src/assets/`.
- **Rodar o arquivo pelo `Boto::StaticSite`:** ele serve o `dist/` de um
  spa como fallback do app, sem o `script_name` da view nem o digest.
