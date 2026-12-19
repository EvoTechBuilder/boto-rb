---
title: Create the solution
parent: Getting started
lang: en
permalink: /getting-started/create-the-solution/
nav_order: 2
---

# Create the solution

In this chapter you create the `store` solution with `boto new`, install the root gems with `bin/setup` and check the files the command generated. No project exists yet: they come in chapter 3.

## Step 1: see the command options

```bash
boto help new
```

```text
Usage: boto new <name>

Create a new solution

Options:
  --database DRIVER   Database driver, default sqlite: postgres or sqlite
  --dev-container     Add a dev container (.devcontainer/) with Ruby and the database
```

The default database is SQLite, so you don't need to install anything beyond the CLI.

## Step 2: create the solution

```bash
boto new store
```

```text
create store/.dockerignore
create store/.gitignore
create store/.rubocop.yml
create store/.ruby-version
create store/AGENTS.md
create store/Botofile
create store/Gemfile
create store/Gemfile.projects
create store/bin/boto
create store/bin/console
create store/bin/dev
create store/bin/setup
Next: cd store && boto add webapi api
```

The CLI hint suggests the name `api`. The tutorial uses `sales` for the API project, so use that name in chapter 3.
{: .note }

`boto new` also generates `AGENTS.md`. The tutorial does not change it.

## Step 3: go into the folder and read the Botofile

```bash
cd store
cat Botofile
```

The Botofile is the description of the solution, written in Ruby. For now it only has the name and the database; the lines with `#` are examples that `boto new` leaves commented out:

```ruby
solution "store"
database :sqlite

# project "domain", template: :library
# project "api",    template: :webapi, refs: %w[domain]
```
{: data-file="Botofile" }

## Step 4: check the Gemfile

The root `Gemfile` loads the framework and the test group, and at the end loads `Gemfile.projects`, which is generated:

```ruby
# frozen_string_literal: true

source "https://rubygems.org"

gem "boto-rb", "~> 3.0.1", require: "boto"
gem "boto-rb-cli", "~> 3.0.1", require: "boto/cli"

# Style for the whole solution (.rubocop.yml): bundle exec rubocop
group :development, :test do
  gem "rubocop", "~> 1.93", require: false
  gem "rubocop-minitest", "~> 0.41", require: false
  gem "rubocop-performance", "~> 1.27", require: false
end

# Project tests run on Minitest, a bundled gem: Bundler only loads it when the Gemfile lists it.
group :test do
  gem "minitest", "~> 6.0"
end

# Gems of each project (apps/*/Gemfile, libs/*/Gemfile, workers/*/Gemfile), written by `boto bundle`.
eval_gemfile "Gemfile.projects"
```
{: data-file="Gemfile" }

## Step 5: install the gems

```bash
bin/setup
```

```text
Fetching gem metadata from https://rubygems.org/.........
Resolving dependencies...
The following gems are missing
 * rubocop (1.93.0)
 * rubocop-minitest (0.41.0)
 * rubocop-performance (1.27.0)
 * minitest (6.1.0)
 * json (3.3.1)
 * language_server-protocol (3.17.0.6)
 * lint_roller (1.1.0)
 * parallel (2.3.0)
 * parser (3.3.14.0)
 * rainbow (3.1.1)
 * regexp_parser (2.13.4)
 * rubocop-ast (1.54.0)
 * ruby-progressbar (1.13.0)
 * unicode-display_width (3.3.0)
 * drb (2.3.0)
 * prism (2.3.0)
 * prism (2.3.0)
 * openssl (4.1.0)
 * ast (2.4.3)
 * racc (1.8.1)
 * unicode-emoji (4.3.0)
Install missing gems with `bundle install`
Fetching gem metadata from https://rubygems.org/.........
Resolving dependencies...
Fetching json 3.3.1
Fetching language_server-protocol 3.17.0.6
Fetching lint_roller 1.1.0
Fetching prism 2.3.0 (arm64-darwin)
Fetching minitest 6.1.0
Fetching ast 2.4.3
Fetching openssl 4.1.0
Fetching drb 2.3.0
Fetching parallel 2.3.0
Installing lint_roller 1.1.0
Fetching racc 1.8.1
Installing drb 2.3.0
Fetching parser 3.3.14.0
Installing ast 2.4.3
Fetching rainbow 3.1.1
Installing parallel 2.3.0
Fetching regexp_parser 2.13.4
Installing json 3.3.1 with native extensions
Fetching rubocop-ast 1.54.0
Installing language_server-protocol 3.17.0.6
Fetching ruby-progressbar 1.13.0
Fetching unicode-emoji 4.3.0
Installing rainbow 3.1.1
Fetching unicode-display_width 3.3.0
Fetching rubocop 1.93.0
Installing regexp_parser 2.13.4
Fetching rubocop-minitest 0.41.0
Installing minitest 6.1.0
Installing racc 1.8.1 with native extensions
Installing openssl 4.1.0 with native extensions
Fetching rubocop-performance 1.27.0
Installing ruby-progressbar 1.13.0
Installing rubocop-ast 1.54.0
Installing unicode-display_width 3.3.0
Installing rubocop-minitest 0.41.0
Installing rubocop-performance 1.27.0
Installing unicode-emoji 4.3.0
Installing parser 3.3.14.0
Installing rubocop 1.93.0
Installing prism 2.3.0 (arm64-darwin)
Bundle complete! 6 Gemfile dependencies, 53 gems now installed.
Use `bundle info [gemname]` to see where a bundled gem is installed.
Done. Run bin/dev to start the solution.
```

`bin/setup` checks and installs the root gems. Then it copies the projects' `.env.example` files and runs the migrations of the projects that have a database. Since there are no projects yet, it only does the gems part.

## Step 6: check Gemfile.projects and the folder

```bash
cat Gemfile.projects
```

```text
# Generated by `boto bundle` from the Gemfile of each project. Do not edit:
# add gems to apps/<project>/Gemfile (or libs/, workers/) and run `boto bundle`.
```

This file is generated by `boto bundle`. Don't edit it by hand: each project's gems enter it when you add the project.

```bash
ls -la
```

```text
total 88
drwxr-xr-x@ 11 user  staff    352 Dec  3 15:59 .
drwxr-xr-x@ 29 user  staff    928 Dec  3 15:59 ..
-rw-r--r--@  1 user  staff     86 Dec  3 15:59 .dockerignore
-rw-r--r--@  1 user  staff    141 Dec  3 15:59 .gitignore
-rw-r--r--@  1 user  staff      7 Dec  3 15:59 .ruby-version
-rw-r--r--@  1 user  staff  12291 Dec  3 15:59 AGENTS.md
-rw-r--r--@  1 user  staff    130 Dec  3 15:59 Botofile
-rw-r--r--@  1 user  staff    406 Dec  3 15:59 Gemfile
-rw-r--r--@  1 user  staff   6951 Dec  3 15:59 Gemfile.lock
-rw-r--r--@  1 user  staff    157 Dec  3 15:59 Gemfile.projects
drwxr-xr-x@  6 user  staff    192 Dec  3 15:59 bin
```

The `ls -la` output shows the owner and group of the files, which change from machine to machine.
{: .note }

**What happened.** The solution is the root of everything: a Botofile describes the projects, and a single `Gemfile` with a `Gemfile.lock` applies to the whole solution. See [Solutions and projects]({{ '/guide/solutions/' | relative_url }}).
{: .note }

**Next chapter:** [Your first API]({{ '/getting-started/your-first-api/' | relative_url }}).
