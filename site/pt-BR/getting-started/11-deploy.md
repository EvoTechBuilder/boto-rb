---
title: Deploy
parent: Primeiros passos
lang: pt-BR
permalink: /getting-started/deploy/
nav_order: 11
---

# Deploy

Neste capítulo você prepara o `sales` para produção com `boto deploy prepare`, que gera uma solution reduzida só com o que o serviço precisa, e depois constrói a imagem Docker do serviço. Cada serviço tem o próprio Dockerfile e a própria imagem, sem o código dos outros.

Este capítulo precisa do Docker rodando. Se você não tiver o Docker, leia os passos 1 a 4 para entender o que é gerado, e pule o build.

## Passo 1: ver as opções do deploy

```bash
bin/boto help deploy
```

```text
Usage: boto deploy [--shutdown-timeout N] [--drain-delay N]
       boto deploy prepare <project> --out DIR

Prepare and run a service for production

Options:
  --out DIR              Directory of the reduced solution, outside the solution (prepare)
  --shutdown-timeout N   Seconds to wait for requests in flight on shutdown (default 25)
  --drain-delay N        Seconds to keep serving after readiness turns 503 (default 0)
  --processes N          Production processes: N, or auto for the CPU count (default 1)
```

O `--out` tem que ser uma pasta fora da solution. Os exemplos abaixo usam `../deploy/sales`, ao lado de `store/`.

## Passo 2: preparar o sales

```bash
bin/boto deploy prepare sales --out ../deploy/sales
```

```text
Fetching gem metadata from https://rubygems.org/.......
Fetching console 1.38.0
...
Installing sqlite3 2.10.2 (arm64-darwin)
Bundle complete! 8 Gemfile dependencies, 40 gems now installed.
Gems in the groups 'development', 'test', 'boto_project_storefront' and 'boto_project_gateway' were not installed.
Bundled gems are installed into `./vendor/bundle`
Preparing sales in ../deploy/sales
  projects  sales, catalog
  skipped   storefront, gateway
Ready: run `boto deploy` in ../deploy/sales
```

O comando copiou para `../deploy/sales` o fecho de referências do `sales`: ele mesmo e o `catalog`, que ele referencia. O `storefront` e o `gateway` ficaram de fora, porque cada um é um serviço próprio. As gems instaladas são só as dos grupos de produção.

As linhas `Fetching` e `Installing` foram omitidas com `...`. O nome das gems e as versões mudam conforme o seu bundle.
{: .note }

## Passo 3: conferir o que foi copiado

```bash
ls -l ../deploy/sales
```

```text
total 48
-rw-r--r--@ 1 user  wheel   222 Dec  3 16:22 Botofile
-rw-r--r--@ 1 user  wheel   428 Dec  3 16:22 Gemfile
-rw-r--r--@ 1 user  wheel  9228 Dec  3 16:22 Gemfile.lock
-rw-r--r--@ 1 user  wheel   480 Dec  3 16:22 Gemfile.projects
drwxr-xr-x@ 3 user  wheel    96 Dec  3 16:22 apps
drwxr-xr-x@ 3 user  wheel    96 Dec  3 16:22 libs
drwxr-xr-x@ 3 user  wheel    96 Dec  3 16:22 vendor
```

O Botofile da pasta de deploy só declara o que sobrou:

```bash
cat ../deploy/sales/Botofile
```

```ruby
solution "store"
database :sqlite

# project "domain", template: :library
# project "api",    template: :webapi, refs: %w[domain]
project "sales", template: :webapi, refs: %w[catalog]
project "catalog", template: :library
```

A `.bundle/config` diz ao bundle quais grupos não instalar, e confirma que a pasta foi preparada para produção:

```bash
cat ../deploy/sales/.bundle/config
```

```yaml
---
BUNDLE_DEPLOYMENT: "true"
BUNDLE_WITHOUT: "development:test:boto_project_storefront:boto_project_gateway"
```

O comando não copia os bancos SQLite locais, então a pasta de deploy não leva dados de desenvolvimento:

```bash
find ../deploy/sales -name "*.sqlite3" | wc -l
```

```text
       0
```

O `Gemfile.projects` da pasta de deploy ainda lista as gems dos grupos que o deploy não instala. O bundle avisa e não as instala. Isso não atrapalha o serviço.
{: .note }

## Passo 4: ver o Dockerfile do sales

O `boto add webapi` gerou um Dockerfile em `apps/sales/`. Ele constrói a partir da raiz da solution, roda o `boto deploy prepare` na imagem de build e sobe só o serviço:

```dockerfile
# syntax=docker/dockerfile:1
# Built from the solution root: docker build -f apps/sales/Dockerfile -t sales .
ARG RUBY_VERSION=4.0.10
ARG PROJECT=sales

FROM ruby:${RUBY_VERSION}-slim AS build
ARG PROJECT
RUN apt-get update && apt-get install -y --no-install-recommends build-essential libssl-dev \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY . .
# Credentials of private gem servers, if any: docker build --secret id=bundle_config,src=$HOME/.bundle/config
RUN --mount=type=secret,id=bundle_config,target=/root/.bundle/config \
    bundle install && bundle exec boto deploy prepare ${PROJECT} --out /app

FROM ruby:${RUBY_VERSION}-slim
RUN useradd --create-home --uid 1000 boto
WORKDIR /app
COPY --from=build --chown=boto:boto /app /app
USER boto
# The ruby image points BUNDLE_APP_CONFIG at /usr/local/bundle; the gems of /app are set up in /app/.bundle.
ENV BOTO_ENV=production BUNDLE_APP_CONFIG=/app/.bundle
EXPOSE 3000
CMD ["bundle", "exec", "boto", "deploy"]
```
{: data-file="apps/sales/Dockerfile" }

A primeira etapa instala as dependências e prepara a pasta reduzida. A segunda copia só o resultado para uma imagem limpa, roda como usuário sem privilégios e expõe a porta 3000. O comentário no topo mostra a tag `sales`; o tutorial usa `store-sales-tutorial` no próximo passo.

## Passo 5: construir a imagem

Confira que o Docker está rodando:

{% raw %}
```bash
docker info --format "{{.ServerVersion}}"
```
{% endraw %}

```text
29.8.2
```

A versão aparece se o daemon estiver no ar. A sua pode ser outra.

Na raiz de `store/`, construa a imagem do `sales`. O contexto é a raiz da solution, por isso o ponto no fim:

```bash
docker build --progress=plain -f apps/sales/Dockerfile -t store-sales-tutorial .
```

```text
#0 building with "orbstack" instance using docker driver

#1 [internal] load build definition from Dockerfile
#1 transferring dockerfile: 1.01kB 0.0s done
#1 DONE 0.1s
...
#15 naming to docker.io/library/store-sales-tutorial:latest done
#15 unpacking to docker.io/library/store-sales-tutorial:latest
#15 unpacking to docker.io/library/store-sales-tutorial:latest 1.7s done
#15 DONE 2.5s
```

O build mostra todas as etapas; o trecho do meio foi omitido com `...`. A primeira linha mostra o builder do Docker da sua máquina, que pode ser outro.
{: .note }

Confira a imagem:

```bash
docker image ls store-sales-tutorial
```

```text
IMAGE                         ID             DISK USAGE   CONTENT SIZE   EXTRA
store-sales-tutorial:latest   b480f1ebad40        344MB         96.2MB        
```

A imagem contém só o `sales`, o `catalog` e as gems de produção. O `storefront` e o `gateway` não entram nela: cada um vai para o seu próprio deploy.

Quando terminar, apague a imagem de teste com `docker image rm store-sales-tutorial`.
{: .note }

**O que aconteceu.** O `boto deploy prepare` gerou uma solution reduzida, com só o fecho de referências do serviço e as gems de produção. O Dockerfile a empacota numa imagem própria, e cada serviço tem a sua. Quem sobe a imagem roda `boto deploy`, que serve o `sales` sem reload, em produção. Veja [Deploy]({{ '/guide/deploy/' | relative_url }}).
{: .note }

Você chegou ao fim do tutorial. Para o que não foi coberto aqui, comece pelo [Guia]({{ '/guide/' | relative_url }}), e para a lista completa de comandos, pela [referência da CLI]({{ '/reference/cli/' | relative_url }}).

O [exemplo store](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/store) é a solution que este tutorial monta, como ela fica no fim do capítulo 11. O [taskboard](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/taskboard), a [clinic-api](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/clinic-api), o [kitchen](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/kitchen) e o [helpdesk](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/helpdesk) mostram mais do Boto, e todos estão na pasta [examples](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples).
