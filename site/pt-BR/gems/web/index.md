---
title: Web
parent: Gems
lang: pt-BR
permalink: /gems/web/
nav_order: 1
has_children: true
has_toc: false
---

# Web

A `boto-rb-web` é a gem do template `web`: páginas com estado, renderizadas no servidor e atualizadas no navegador, sem Node. O `boto add web` a declara no projeto:

```bash
boto add web painel
```

Uma página é um endpoint mais uma view. O endpoint é um `Boto::Endpoint` em `endpoints/`, do mesmo tipo de um endpoint JSON: tem a rota, os params e os dados que a página mostra. A view é um `Boto::View` em `views/`, ao lado do template: ela monta o que o endpoint devolve, guarda o estado reativo e roda as ações no servidor. O que o template consegue ler no navegador vira JavaScript e reage sem request; o resto roda no servidor.

Componentes são pedaços de tela reutilizáveis. Eles têm o mesmo estado reativo e as mesmas ações, mas não têm rota: recebem dados por props ou de um endpoint próprio (`source`).

O [exemplo store](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/store) tem um projeto web `storefront`: uma página de produtos com um botão de compra que faz o pedido sem recarregar a página. O [exemplo kitchen](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/kitchen) é uma solution inteira neste template: a página de pedido do garçom e o quadro da cozinha, que se atualizam ao vivo, com componentes no layout.

## Páginas

- [Criando um projeto web]({{ '/gems/web/project/' | relative_url }}): criar o projeto, as pastas e os geradores.
- [Páginas e views]({{ '/gems/web/pages/' | relative_url }}): o endpoint, a view, as ações e os objetos do navegador.
- [Componentes]({{ '/gems/web/components/' | relative_url }}): props, os quatro papéis, `source`, `content` e `model`.
- [O template]({{ '/gems/web/template/' | relative_url }}): eventos e ligações, o que roda no navegador, helpers, animações e hooks.
- [Formulários]({{ '/gems/web/forms/' | relative_url }}): campos e erros a partir do schema do endpoint, com e sem JavaScript.
- [Layouts e estilos]({{ '/gems/web/styles/' | relative_url }}): o layout, o CSS, as imagens e o Tailwind.
- [Atualizações ao vivo]({{ '/gems/web/live/' | relative_url }}): `subscribe` e `publish`.
- [Testes, segurança e avisos]({{ '/gems/web/checks/' | relative_url }}): os testes de uma view, a segurança e os avisos do `boto check`.

## UI

- [Kit de UI oficial]({{ '/gems/web/ui/' | relative_url }}): as peças da `boto-rb-ui`, cada uma com um exemplo.
- [Criando kits de UI]({{ '/gems/web/ui-kits/' | relative_url }}): como um kit funciona e como escrever o seu.
