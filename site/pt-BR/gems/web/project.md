---
title: Criando um projeto web
parent: Web
grand_parent: Gems
lang: pt-BR
permalink: /gems/web/project/
nav_order: 1
---

# Criando um projeto web

Os primeiros comandos, as pastas do projeto e a regra que mantém as páginas longe do código de negócio.

```bash
boto add web painel
boto add web painel --css tailwind
```

O template `web` gera uma página `home` com um contador: o endpoint `home`, a view `home` com o template, um layout e os plugins de segurança em `config/plugins.rb`. `--css tailwind` adiciona a gem `tailwindcss-ruby` e um `application.css` com `@import "tailwindcss"`. Sem a opção, o CSS é o global e simples.

## A cadeia: endpoint, view e template

Uma página lê os dados pelo seu endpoint, e por mais nada:

```text
view (views/)                ---call_endpoint, reload--->  endpoint (endpoints/)
component (components/)      ---source, call_endpoint--->  endpoint (endpoints/)
endpoint (endpoints/)        ---operation (escritas)---->  operation (operations/)  <--> repository <--> banco
operation                    ---publish----------------->  subscribe: a view roda o endpoint dela de novo
```

- **A view só vê o que o endpoint devolve.** O `call` do endpoint devolve os dados, já serializados pelo `returns`, e o `mount` da view recebe esse valor. A view nunca tem uma operation, um repository ou um model.
- **O endpoint pode ler o repository direto.** Um `GET` que só lista dados não precisa de operation. Regra de negócio e escrita passam por uma operation.
- **Uma página, um endpoint.** Uma página com dados de várias fontes não junta endpoints na view: o endpoint dela chama as operations e devolve tudo junto, num request só. Dentro de um endpoint, `concurrently` roda as chamadas independentes em paralelo.
- **Dados comuns a todas as páginas** (o usuário logado no layout) vêm de um componente com endpoint próprio (`source`), e não repetidos no retorno de cada página.
- **Tempo real:** um `publish` só avisa a view. O dado não vai junto com o aviso: a view roda o endpoint dela de novo, com o `:auth` e o `authorize` dele.

Cada camada é conferida no boot e pelo `boto check`. Veja [A regra é conferida](#a-regra-é-conferida).

## Pastas e namespaces

```
apps/painel/src/
├── endpoints/
│   ├── orders/
│   │   └── index.rb            # Painel::Orders::Index, o endpoint da página (Boto::Endpoint)
│   └── home/
│       └── index.rb
├── views/
│   ├── orders/
│   │   ├── index.rb            # Painel::Views::Orders::Index, a view (Boto::View)
│   │   ├── index.html.erb      # o template da página
│   │   └── index.css           # opcional: estilo só desta página
│   ├── home/
│   │   ├── index.rb
│   │   └── index.html.erb
│   ├── _components/
│   │   ├── cart.html.erb       # o template do componente
│   │   └── cart.css            # opcional: estilo só deste componente
│   └── _layouts/
│       └── application.html.erb
├── components/
│   └── cart.rb                 # Painel::Components::Cart
├── helpers/                    # módulos com extend Boto::Helper
└── assets/
    ├── application.css         # CSS global
    └── hooks/                  # módulos JavaScript (veja O template)
```

- Cada página são dois arquivos com o mesmo caminho em duas pastas. `endpoints/orders/index.rb` é o endpoint (`Painel::Orders::Index`), e `views/orders/index.rb` é a view (`Painel::Views::Orders::Index`). O template é `views/orders/index.html.erb`, e o `.css` com escopo fica ao lado dele.
- O boot recusa uma view sem o endpoint dela, uma view sem o template e uma view numa pasta de versão (`endpoints/vN/`): o endpoint é quem espelha a view, e é ele quem tem a rota.
- Os componentes ficam em `components/`, sob `Painel::Components`, e o template e o estilo ficam em `views/_components/`. Um componente nunca vira página e nunca tem rota.
- A pasta `_layouts/` guarda os layouts.
- Um componente e uma pasta de página com o mesmo nome não colidem: cada um tem o próprio namespace.

## A regra é conferida

Uma view e um componente leem os dados pelo endpoint deles, nunca pelas operations, repositories ou models do projeto ou das refs.

- **`boto check` falha** com uma view ou um componente que usa uma operation, um repository, um model ou uma constante dessas pastas. A checagem lê o arquivo com o Prism e aponta o arquivo e a linha de cada uso, e a mensagem diz para ler pelo endpoint (`call_endpoint`, ou `source` num componente).
- **Em development e test,** o boot faz a mesma análise e levanta `Boto::View::LayerError` com cada uso e o caminho certo, antes de o código rodar. É uma checagem estática dos arquivos, não na chamada. Em produção ela não roda.

## Gerando views e componentes

```bash
boto g view painel orders/show            # o endpoint GET /orders/:id (se faltar), o schema, a view e os testes
boto g view painel orders/index get /orders
boto g component painel cart --source orders/show   # src/components/cart.rb, o template e o teste
```

Os geradores só funcionam em projetos `web`.

- `boto g view` escreve a view em `views/` e o template ao lado dela. Se o projeto não tem um endpoint com esse nome, ele escreve o endpoint também, em `endpoints/`, com o schema dele e o teste do endpoint, que chama `call` direto. Se o endpoint existe, só a view é escrita.
- Uma view é uma página: `boto g view` aceita só rotas `get`. Para outro verbo, escreva um endpoint com `boto g endpoint`, que é o mesmo num projeto web.
- `boto g component` escreve o componente em `components/`, com a tag `boto-cart`, e o template em `views/_components/`. `--source` nomeia um endpoint do projeto (`orders/show`), e o componente monta a partir dele: o gerador recusa um endpoint que não existe.
