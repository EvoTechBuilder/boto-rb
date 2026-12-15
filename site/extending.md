---
title: Extending Boto
lang: en
permalink: /extending/
nav_order: 5
---

# Extending Boto

Plugins (`plugin.use`) and project templates (`boto add`) can come from gems. `boto plugin new` generates the skeleton:

```bash
boto plugin new boto-auditoria --plugin auditoria --template painel --http
```

```
boto-auditoria/
├── .rubocop.yml                               # style: inherits boto-rb-cli
├── lib/boto/auditoria.rb                     # entry point (Zeitwerk)
├── lib/boto/plugins/auditoria.rb             # Boto::Plugins::Auditoria < Boto::Plugin
└── lib/boto/templates/painel/
    ├── template.rb                           # Boto::Template.define :painel
    └── files/                                # the project skeleton (.erb)
```

```ruby
Boto::Template.define :painel do |t|
  t.folder "apps"                       # apps, libs or workers
  t.http true                           # boto run starts it and it has endpoints
  t.files File.join(__dir__, "files")
end
```
{: data-file="lib/boto/templates/painel/template.rb" }

With the gem in the solution's Gemfile, nothing else needs to be configured:

- **`plugin.use :auditoria`** finds the plugin;
- **`boto templates list`** shows the `painel` template;
- **`boto add painel admin --refs catalogo`** generates the project.

Only templates from the gems in the bundle count, and the official names (`webapi`, `library`...) cannot be redefined.
