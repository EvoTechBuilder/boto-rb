---
title: Estendendo o Boto
lang: pt-BR
permalink: /extending/
nav_order: 5
---

# Estendendo o Boto

Plugins (`plugin.use`) e templates de projeto (`boto add`) podem vir de gems. O `boto plugin new` gera o esqueleto:

```bash
boto plugin new boto-auditoria --plugin auditoria --template painel --http
```

```
boto-auditoria/
├── .rubocop.yml                               # estilo: herda da boto-rb-cli
├── lib/boto/auditoria.rb                     # entrada (Zeitwerk)
├── lib/boto/plugins/auditoria.rb             # Boto::Plugins::Auditoria < Boto::Plugin
└── lib/boto/templates/painel/
    ├── template.rb                           # Boto::Template.define :painel
    └── files/                                # o esqueleto do projeto (.erb)
```

```ruby
Boto::Template.define :painel do |t|
  t.folder "apps"                       # apps, libs ou workers
  t.http true                           # o boto run sobe e tem endpoints
  t.files File.join(__dir__, "files")
end
```
{: data-file="lib/boto/templates/painel/template.rb" }

Com a gem no Gemfile da solution, nada mais precisa ser configurado:

- **`plugin.use :auditoria`** encontra o plugin;
- **`boto templates list`** mostra o template `painel`;
- **`boto add painel admin --refs catalogo`** gera o projeto.

Só entram templates das gems do bundle, e os nomes oficiais (`webapi`, `library`...) não podem ser redefinidos.
