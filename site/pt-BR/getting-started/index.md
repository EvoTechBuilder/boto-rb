---
title: Primeiros passos
lang: pt-BR
permalink: /getting-started/
nav_order: 2
has_children: true
---

# Primeiros passos

Este tutorial constrói do zero uma pequena loja, a solution `store`, e leva o app até o deploy. Cada capítulo parte do estado em que o anterior terminou, e todos os comandos e saídas mostrados foram executados de verdade com o CLI do Boto.

A loja tem quatro projetos, e cada um mostra uma parte do Boto:

```text
store/
├── libs/catalog/        library: o model de produto, compartilhado
├── apps/sales/          webapi: a API de produtos e pedidos (referencia catalog)
├── apps/storefront/     web: a vitrine, com páginas renderizadas no servidor (referencia sales)
└── apps/gateway/        gateway: serve tudo numa porta só (referencia sales e storefront)
```

O `catalog` só enxerga o próprio código. O `sales` usa o `catalog` porque o declara como referência, e o `storefront` usa o repository e a operation do `sales` direto, pela mesma referência. O gateway junta os três no `bin/dev`.

## O que você precisa

- **Ruby 3.4 ou mais novo.** O tutorial foi executado com Ruby 4.0.
- **Docker**, opcional, só para o capítulo 11 (o build da imagem). Sem ele, o resto do tutorial funciona.
- Um terminal e um editor de texto.

Os comandos rodam no terminal. A pasta `store/` é criada no capítulo 2, e os caminhos mostrados nos capítulos são relativos a ela.

Os exemplos mostram a saída real do CLI. A sua pode ter datas, nomes de migration e versões de gems diferentes; isso não muda o que o comando faz.
{: .note }

## Capítulos

1. [Instalação]({{ '/getting-started/installation/' | relative_url }}): instalar a CLI e conferir a versão.
2. [Criar a solution]({{ '/getting-started/create-the-solution/' | relative_url }}): `boto new store`, o Botofile e as pastas.
3. [Sua primeira API]({{ '/getting-started/your-first-api/' | relative_url }}): o projeto `sales`, `bin/dev` e as rotas de teste.
4. [Models e banco de dados]({{ '/getting-started/models-and-database/' | relative_url }}): a library `catalog`, `boto ref`, migrations e o isolamento.
5. [Endpoints e schemas]({{ '/getting-started/endpoints-and-schemas/' | relative_url }}): `boto g endpoint`, schemas, params e erros 404 e 422.
6. [Regras de negócio]({{ '/getting-started/business-rules/' | relative_url }}): a operation `place_order` e o endpoint de pedidos.
7. [Testes]({{ '/getting-started/testing/' | relative_url }}): `boto test`, testes que chamam o endpoint direto.
8. [Protegendo a API]({{ '/getting-started/securing-the-api/' | relative_url }}): autenticação bearer, `skip :auth` e os testes de 401.
9. [Um frontend]({{ '/getting-started/a-frontend/' | relative_url }}): o projeto `web` `storefront`, uma página com os produtos do `sales` e um componente que fecha o pedido no navegador.
10. [Gateway e monitor]({{ '/getting-started/gateway-and-monitor/' | relative_url }}): o gateway, tudo numa porta, e o management UI (o painel e o monitor).
11. [Deploy]({{ '/getting-started/deploy/' | relative_url }}): `boto deploy prepare`, o Dockerfile e a imagem do `sales`.
