---
paths:
  - "site/**"
---

# Site de documentação (`site/`)

Jekyll com o tema just-the-docs e o plugin jekyll-polyglot (proposta 0045).
O inglês é o idioma padrão, na raiz de `site/`; o português fica em
`site/pt-BR/`. O README só aponta para o site.

- **Pares de páginas:** `site/guide/x.md` (`lang: en`) e
  `site/pt-BR/guide/x.md` (`lang: pt-BR`) têm o mesmo `permalink`. Uma
  mudança de conteúdo vale nas duas línguas, no mesmo commit; o inglês é a
  tradução fiel do pt-BR (ou o contrário), sem acrescentar nem cortar, com o
  código idêntico. `script/check_translations.rb` avisa sobre a página pt-BR
  com commit mais antigo que a inglesa.
- **Nomes:** arquivos, pastas e `permalink` em inglês.
- **Front matter:** `title`, `lang`, `permalink`, `nav_order` e, nas filhas,
  `parent`, que casa pelo título do pai (`Guide`/`Guia`,
  `Reference`/`Referência`, `Getting started`/`Primeiros passos`). Depois do
  front matter, `# <title>`: o tema não escreve o `h1`.
- **Formato:** callouts com um parágrafo seguido de `{: .note }` ou
  `{: .warning }`; o caminho de um arquivo vai em `{: data-file="..." }` logo
  depois do bloco, nunca como comentário no código; links internos com
  `{{ '/guide/x/' | relative_url }}` (o polyglot põe o prefixo do idioma).
- **Conteúdo:** exemplos copiados do código ou de uma execução real, nunca
  inventados; uma opção ou flag citada existe no código (`grep` antes). Nada
  de .NET.
- **Tutorial:** todo bloco de comando e de saída de `getting-started/` vem de
  `site/_tutorial/` (arquivos e `output.txt` de uma execução real, repetível
  com o `replay.sh`). Mudou o comportamento que o tutorial mostra: rode o
  capítulo de novo e atualize `_tutorial/` e as duas línguas.
- **Publicação:** o `docs.yml` publica no push na `main` que mexe em `site/`
  (ou no próprio workflow) e no push de uma tag `v*`, só se ela for a maior. Pull request só roda a prova.
  A versão escrita nas páginas é trocada pela skill `release`, antes da
  tag; a de `_tutorial/`, depois da publicação das gems, junto com os
  exemplos (o smoke do `store` compara os dois).
- **Referência:** todo comando do CLI tem um título `` `boto <comando>` `` em
  `reference/cli.md` e todo plugin um `` `:<nome>` `` em
  `reference/plugins.md`, nas duas línguas (`script/check_coverage.rb`
  falha sem eles).
- **Gems:** `gems/index.md` tem uma linha por gem do repositório (o
  `check_coverage.rb` confere) e aponta para a página que a documenta; não
  repete o guia. Uma gem só ganha seção própria quando tem assunto para
  várias páginas (hoje, a Web, com a UI dentro). A documentação de views
  e componentes fica em `gems/web/`; o `guide/views.md` só aponta para lá.
- **Peças do kit de UI:** cada exemplo ao vivo é um arquivo de
  `_includes/ui/`, usado nas duas línguas por `{% include ui/demo.html %}`. O
  `_includes/ui/kit.css` é um link simbólico para o CSS da `boto-rb-ui`:
  nunca copie o CSS para o site.
- **Prova** (de `site/`, com `timeout 300`):
  ```sh
  rm -rf _site && bundle exec jekyll build --strict_front_matter
  LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 bundle exec htmlproofer _site \
    --disable-external --allow-hash-href --swap-urls '^/boto-rb:'
  LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 bundle exec ruby script/check_coverage.rb
  ```
  Sem warning e sem link quebrado. Sem o locale UTF-8, o htmlproofer confere
  0 links e diz que passou.
- **`site/Gemfile.lock`** mantém a plataforma `ruby`
  (`bundle lock --add-platform ruby`).
