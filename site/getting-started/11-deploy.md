---
title: Deploy
parent: Getting started
lang: en
permalink: /getting-started/deploy/
nav_order: 11
---

# Deploy

In this chapter you prepare `sales` for production with `boto deploy prepare`, which generates a reduced solution with only what the service needs, and then builds the service's Docker image. Each service has its own Dockerfile and its own image, without the code of the other services.

This chapter needs Docker running. If you don't have Docker, read steps 1 to 4 to understand what is generated, and skip the build.

## Step 1: see the deploy options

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

The `--out` must be a folder outside the solution. The examples below use `../deploy/sales`, next to `store/`.

## Step 2: prepare sales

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

The command copied to `../deploy/sales` the reference closure of `sales`: itself and `catalog`, which it references. `storefront` and `gateway` were left out, because each one is its own service. The installed gems are only the ones from the production groups.

The `Fetching` and `Installing` lines were omitted with `...`. The gem names and versions change with your bundle.
{: .note }

## Step 3: check what was copied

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

The Botofile in the deploy folder only declares what remains:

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

The `.bundle/config` tells the bundle which groups not to install, and confirms that the folder was prepared for production:

```bash
cat ../deploy/sales/.bundle/config
```

```yaml
---
BUNDLE_DEPLOYMENT: "true"
BUNDLE_WITHOUT: "development:test:boto_project_storefront:boto_project_gateway"
```

The command does not copy the local SQLite databases, so the deploy folder does not carry development data:

```bash
find ../deploy/sales -name "*.sqlite3" | wc -l
```

```text
       0
```

The `Gemfile.projects` in the deploy folder still lists the gems of the groups that the deploy does not install. Bundle warns and does not install them. This does not affect the service.
{: .note }

## Step 4: look at sales' Dockerfile

`boto add webapi` generated a Dockerfile in `apps/sales/`. It builds from the solution root, runs `boto deploy prepare` in the build image and starts only the service:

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

The first stage installs the dependencies and prepares the reduced folder. The second copies only the result into a clean image, runs as an unprivileged user and exposes port 3000. The comment at the top shows the `sales` tag; the tutorial uses `store-sales-tutorial` in the next step.

## Step 5: build the image

Check that Docker is running:

{% raw %}
```bash
docker info --format "{{.ServerVersion}}"
```
{% endraw %}

```text
29.8.2
```

The version appears if the daemon is up. Yours may be different.

At the root of `store/`, build the `sales` image. The context is the solution root, which is why there is a dot at the end:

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

The build shows every step; the middle part was omitted with `...`. The first line shows the Docker builder on your machine, which may be different.
{: .note }

Check the image:

```bash
docker image ls store-sales-tutorial
```

```text
IMAGE                         ID             DISK USAGE   CONTENT SIZE   EXTRA
store-sales-tutorial:latest   b480f1ebad40        344MB         96.2MB        
```

The image contains only `sales`, `catalog` and the production gems. `storefront` and `gateway` are not in it: each one goes to its own deploy.

When you finish, delete the test image with `docker image rm store-sales-tutorial`.
{: .note }

**What happened.** `boto deploy prepare` generated a reduced solution, with only the service's reference closure and the production gems. The Dockerfile packages it into its own image, and each service has its own. Whoever runs the image runs `boto deploy`, which serves `sales` in production, without reload. See [Deploy]({{ '/guide/deploy/' | relative_url }}).
{: .note }

You have reached the end of the tutorial. For what this tutorial does not cover, start with the [Guide]({{ '/guide/' | relative_url }}), and for the full list of commands, the [CLI reference]({{ '/reference/cli/' | relative_url }}).

The [store example](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/store) is the solution this tutorial builds, as it is at the end of chapter 11. The [taskboard](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/taskboard), the [clinic-api](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/clinic-api), the [kitchen](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/kitchen) and the [helpdesk](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/helpdesk) show more of Boto, and all of them are in the [examples](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples) folder.
