---
title: Installation
parent: Getting started
lang: en
permalink: /getting-started/installation/
nav_order: 1
---

# Installation

In this chapter you install the Boto CLI and check that the `boto` command responds. Nothing of the project is created yet.

## Step 1: check Ruby

```bash
ruby -v
```

```text
ruby 4.0.10 (2026-11-19 revision a704b7cd95) +PRISM [arm64-darwin23]
```

Boto needs Ruby 3.4 or newer. Your version and platform may be different.

## Step 2: install the CLI

```bash
gem install boto-rb-cli
```

This gem provides the `boto` command and installs the framework core along with it.

## Step 3: check the installation

```bash
gem list boto-rb-cli
```

```text
boto-rb-cli (3.1.0)
```

```bash
boto --version
```

```text
boto 3.1.0 (ruby 4.0.10)
```

The `boto help` command lists the CLI commands:

```bash
boto help
```

```text
Boto 3.1.0 - Ruby framework for APIs and microservices organized as solutions

Usage: boto <command> [options]

Commands:
  new           Create a new solution
  add           Add a project to the solution
  ref           Add a reference between projects
  generate      Generate a schema, model, endpoint, operation, repository, migration, view, component or oidc-login with its test
  graph         Show the dependency graph of the solution
  check         Check that projects only use the projects they reference
  run           Run the solution's services in one process
  test          Run the tests of the solution's projects
  openapi       Print or write the OpenAPI document of a project
  db            Apply, undo or list the migrations of the projects with :database
  templates     List template gems and add one to the Gemfile
  plugin        Create a gem that extends Boto (plugin, template, UI kit or a mix)
  bundle        Merge the projects' Gemfiles and run bundle
  deploy        Prepare and run a service for production
  console       Open an IRB session with the solution's code loaded
  client        Write the typed API client of frontend projects into src/api/
  credentials   Edit or show the encrypted credentials of a project

Options:
  -h, --help      Show this help
  -v, --version   Show the version

Run "boto help <command>" for the options of a command.
Docs: https://github.com/EvoTechBuilder/boto-rb
```

**What happened.** The CLI is a gem like any other. The `boto` command creates solutions, adds projects and runs everything from there. The environment details are in [Development environment]({{ '/guide/development/' | relative_url }}).
{: .note }

**Next chapter:** [Create the solution]({{ '/getting-started/create-the-solution/' | relative_url }}).
