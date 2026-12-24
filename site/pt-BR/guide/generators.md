---
title: Gerando código
parent: Guia
lang: pt-BR
permalink: /guide/generators/
nav_order: 21
---

# Gerando código

O `boto generate` (ou `boto g`) cria o arquivo na pasta certa, com o namespace do projeto, e o teste em `test/`. Esta página mostra os comandos, os tipos de campo e as convenções de endpoint.

```bash
boto g schema catalogo product name:string price:float tags:[string] available_on:date?
boto g endpoint catalogo products/show          # GET /products/:id, --returns product
boto g endpoint catalogo products/publish post /products/:id/publish
boto g operation catalogo create_product
boto g model catalogo product id:integer name:string
boto g model catalogo product name:string image:attachment
boto g schema catalogo product "image:file{image/png,image/jpeg}"
boto g storage catalogo s3
```

- **Tipos dos campos:** `string`, `integer`, `float`, `boolean`, `date`, `time`, `local_time` (um `Boto::LocalTime`, com a coluna `time` na migration), listas (`[tipo]`) e outros schemas do projeto pelo nome. Um `?` no fim torna o campo opcional.
- **Arquivos:** `attachment` num `model` ou numa `migration` é um arquivo guardado (`Boto::Attachment`, numa coluna `json`). `file{image/png,image/jpeg}` num `schema` é um upload (`Boto::FormFile` com esses `types:`); ponha aspas, por causa das chaves. `boto g storage <projeto> [s3|r2]` escreve o `config/storage.yml` (os serviços `test` e `local`, e o de nuvem quando pedido), as linhas `app.storage` dos ambientes e a gem de storage no Gemfile do projeto; depois rode `boto bundle`. Veja [Upload de arquivos]({{ '/guide/uploads/' | relative_url }}).
- **Jobs:** `boto g job pedidos issue_invoice order_id:integer` escreve o job e o teste dele; `boto g step pedidos invoice_open_orders` escreve o step de um lote, o reader, o processor e o writer dele, e o teste do processor. Veja [Jobs]({{ '/guide/jobs/' | relative_url }}).
- **Testes gerados:** falham com `flunk` até serem escritos, para não passar verde sem asserção. `--skip-tests` pula o teste num comando, e `generators tests: false` no Botofile desliga para a solution, com exceção por projeto em `generators: { tests: true }`.
- **Endpoints por convenção:** sem verbo e rota, a ação do nome decide: `index` (`GET /products`), `show` (`GET /products/:id`), `create` (`POST /products`), `update` (`PATCH /products/:id`), `destroy` (`DELETE /products/:id`) e `search` (`QUERY /products/search`). Os schemas `product`, `product_input` e `product_filter` entram quando existem (`--no-body` e `--no-returns` desligam), e a saída resume o que foi decidido. Outra ação pede verbo e rota. `:id` e `:<algo>_id` sem tipo viram `Integer`.
- **Arquivos existentes:** nunca são sobrescritos sem `--force`.
- **Operations:** são verbos sem pasta (`create_product`), porque endpoints e operations dividem o namespace do projeto.
