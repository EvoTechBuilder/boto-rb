---
name: release
description: Use ao gerar uma versão do Boto (release, bump de versão, nova tag). Troca a versão nas gems, no CHANGELOG, no CLAUDE.md e no site, faz o commit, cria a tag e faz o push da main e da tag.
---

# Gerar uma versão do Boto

A tag `v*` publica as gems (`ci.yml`, depois de todos os testes) e o site
(`docs.yml`). Por isso a versão do site é trocada **antes** da tag: o site
publicado mostra a versão da tag. O `ci.yml` continua rodando a cada push na
`main`.

Chamar esta skill é o pedido de push: ela termina com a `main` e a tag no
`origin`.

## 1. Conferir antes

- Branch `main`, árvore limpa (`git status --short` vazio) e em dia com o
  `origin` (`git fetch origin && git status -sb`, sem `behind`).
- Versão atual: `ruby -e 'puts File.read("gems/boto-rb/lib/boto/version.rb")[/"(.+)"/, 1]'`.
- Versão nova: a que o usuário disse; se não disse, deduza pela seção
  `## [Unreleased]` do `CHANGELOG.md`, conforme o semver:
  - `Removed` ou breaking change: major (`3.1.0` -> `4.0.0`), com o guia
    `site/guide/upgrading-to-<major>.md` nas duas línguas;
  - `Added` ou `Changed`: minor (`3.1.0` -> `3.2.0`);
  - só `Fixed`: patch (`3.1.0` -> `3.1.1`).

  Mostre a versão escolhida e o motivo, e espere o usuário confirmar.
- `## [Unreleased]` vazio: pare e avise; não há o que lançar.
- A tag `v<nova>` ainda não existe (`git tag -l v<nova>` vazio).

## 2. Trocar a versão

Com `OLD` e `NEW` sem o `v` (ex.: `OLD=3.1.0 NEW=3.2.0`):

- **Gems:** o `VERSION` de cada `gems/*/lib/**/version.rb`:
  ```sh
  grep -rl --include=version.rb "VERSION = \"$OLD\"" gems | xargs sed -i '' "s/VERSION = \"$OLD\"/VERSION = \"$NEW\"/"
  ```
  Confira que nenhuma gem ficou com outra versão:
  `grep -rh --include=version.rb 'VERSION =' gems | sort | uniq -c`.
- **Lockfiles:** `bundle install` na raiz e em `benchmarks/`. Os dois
  mantêm a plataforma `ruby` (`bundle lock --add-platform ruby` se ela sumir).
- **CHANGELOG:** logo abaixo de `## [Unreleased]`, uma linha vazia e
  `## [NEW] - AAAA-MM-DD` (data de hoje); o conteúdo do Unreleased passa a ser
  dessa versão.
- **CLAUDE.md:** `Versão atual: NEW.` no Roadmap.
- **Site:** a versão escrita nas páginas do tutorial (as duas línguas):
  ```sh
  grep -rlF "$OLD" site/getting-started site/pt-BR/getting-started | xargs sed -i '' "/[Bb]oto/s/${OLD//./\\.}/$NEW/g"
  ```
  Só as linhas que citam o Boto mudam: outras gems com a mesma versão
  (`prism`, `marcel`) ficam como estão. Leia o `git diff --stat site/` e
  confira que só mudaram nomes e versões das gems do Boto (`boto-rb-*`,
  `boto NEW`, `Boto NEW`). Se uma linha de outra gem mudou, desfaça essa
  linha. O guia e a referência não levam a versão atual; um "desde a 0.26"
  continua como está.
- **`site/_tutorial/` e exemplos: não aqui.** Os dois passam a NEW juntos no
  passo 5, depois da publicação. O push da `main` roda o `examples.yml`: um
  exemplo que cita uma versão ainda não publicada falha, e o smoke do
  `store` compara a solution que ele prepara com o `site/_tutorial/11-deploy`,
  então os dois precisam estar sempre na mesma versão. O `_tutorial/` fica
  fora do build do site (`exclude` do `_config.yml`), e o site publicado
  pela tag não depende dele.

## 3. Provar

- Prova do site (`.claude/rules/docs-site.md`): build, htmlproofer e
  `check_coverage.rb`.
- `bundle exec rake test` na raiz (ou o comando de testes de cada gem
  alterada desde a última tag). Com teste falhando, pare.

## 4. Commit, tag e push

- Commit pela skill `commit`, com os arquivos pelo nome:
  `chore: release NEW`.
- Tag anotada no commit: `git tag -a vNEW -m "chore: release NEW"`.
- Push, primeiro a `main` e depois a tag (o `ci.yml` roda nas duas; a tag
  publica as gems e o site):
  ```sh
  git push origin main
  git push origin vNEW
  ```
- Push recusado: não force. Pare, mostre o erro e pergunte.

## 5. Exemplos e checksums

Espere o job de publicação do `ci.yml` da tag terminar (`gh run watch` no
run da tag) e confira que `https://rubygems.org/api/v1/versions/<gem>/latest.json`
mostra NEW para cada gem de `gems/` (a API v2 pode guardar em cache um 404 de
antes da publicação). Só então os exemplos e os arquivos de
`site/_tutorial/` (Gemfile, Gemfile.lock, Gemfile.projects, `output.txt`,
AGENTS.md) mudam de versão, e os locks recebem os checksums das gems
publicadas (com os da versão antiga, o `bundle install` de quem clona
recusa as gems):

```sh
grep -rlF --exclude-dir=node_modules --exclude-dir=vendor "$OLD" examples site/_tutorial | xargs sed -i '' "/[Bb]oto/s/${OLD//./\\.}/$NEW/g"
examples/script/record_checksums NEW
examples/script/relock
```

O `relock` relê as dependências das gems do Boto: a troca da versão por texto
não põe no lock uma dependência nova de uma gem (a `protocol-websocket`, na
3.2.0), e o bundle congelado da CI recusa o lock sem ela. Ele não muda a versão
de nenhuma outra gem.

Confira o `git diff --stat examples/ site/_tutorial/` como no passo 2. O
`record_checksums` lê os checksums da API do RubyGems e para se uma gem ainda não está
lá. Um lock só pode mudar nas gems do Boto e nas que elas passaram a exigir, e
mantém as plataformas que tinha.

Antes do commit, `BUNDLE_FROZEN=true bundle install` passa em cada exemplo. Depois
rode como a CI (`BUNDLE_FROZEN=true`,
`BUNDLE_DISABLE_CHECKSUM_VALIDATION=true`, gems de
`examples/script/install_gems`) o `script/smoke` do `store`, que compara
com o `_tutorial/`. Commit pela skill `commit` (`chore: move the examples
to NEW`, com os arquivos pelo nome) e `git push origin main`.

## 6. Fechar

Diga em português a versão, os commits, a tag e o que a tag dispara: a
publicação das gems pelo `ci.yml` e a do site pelo `docs.yml`.
