---
title: Rodando a solution
parent: Guia
lang: pt-BR
permalink: /guide/running/
nav_order: 17
---

# Rodando a solution

O `boto run` sobe os serviços HTTP da solution. Sem argumento, sobe todos a partir da porta 3000; com um projeto, só ele. Esta página cobre o comportamento do processo, as portas e o gateway, que junta a solution numa porta só e mostra o painel `/_boto`.

```bash
boto run                     # todos os serviços HTTP, a partir da porta 3000
boto run pedidos --port 4000 # só um projeto
```

- **Ambiente:** o `boto run` sobe com `BOTO_ENV=development`. Fora dele, o padrão é `production`.
- **Reload automático:** em development, o primeiro request depois de salvar um arquivo em `endpoints/`, `schemas/`, `operations/`, `models/` ou `config/` já usa o código novo, sem reiniciar o processo. Se o código novo não carregar, a resposta é um `500` com o erro, e o servidor segue de pé até a correção. `--no-reload` desliga. Mudanças no `Gemfile`, ou no `Botofile` que adicionam ou removem projetos, pedem reiniciar.
- **Graceful shutdown:** no `SIGTERM` ou `SIGINT`, o readiness passa a responder `503`. Depois de `--drain-delay`, o servidor para de aceitar conexões e espera até `--shutdown-timeout` segundos (25 por padrão) pelos requests em andamento.
- **Portas:** cada projeto pode fixar a própria porta com `PORT` no `.env` da pasta dele (`apps/catalogo/.env`). `PORT=0` pede uma porta livre. Sem `PORT`, a porta segue a sequência a partir de `--port`, pulando as fixas. A `PORT` do processo e a do `.env` da raiz não contam aqui, porque valeriam para todos os projetos. No `app.env`, `PORT` sempre traz a porta em que o projeto está escutando.
- **Host:** o `boto run` escuta em `127.0.0.1`; `--host` ou `BOTO_HOST` trocam (o dev container usa `BOTO_HOST=0.0.0.0`, para as portas encaminhadas alcançarem o servidor).

## Gateway e painel `/_boto`

Com um projeto gateway (gem `boto-rb-gateway`, que o `boto add gateway` grava no Gemfile do projeto), a solution inteira responde numa porta só:

```bash
boto add gateway borda --refs catalogo,users
boto run
```

```
Gateway borda on http://localhost:3000
  catalogo  http://localhost:3000/catalogo   http://localhost:4101
  users     http://localhost:3000/users      http://localhost:53817 (random)
  panel     http://localhost:3000/_boto
```

- **Um prefixo por serviço:** `GET /catalogo/products/1` chega ao `catalogo` como `GET /products/1`. Os serviços rodam no mesmo processo do gateway, sem proxy, e os endpoints não mudam nada.
- **Porta própria também:** cada serviço segue respondendo na porta dele (a `PORT` do projeto ou uma livre), com o mesmo app.
- **Plugins:** `:cors` e `:hosts` do gateway valem para tudo o que passa por ele; os plugins de cada serviço continuam valendo dentro do serviço.
- **OpenAPI e Swagger:** o documento de um serviço montado ganha `servers: [{ url: "/catalogo" }]`, e o Swagger em `/catalogo/docs` chama as rotas com o prefixo.
- **Painel `/_boto`:** lista os serviços com prefixo, porta, health (chamado no mesmo processo), rotas, links do OpenAPI e do Swagger e as variáveis da solution e de cada projeto, com senhas, tokens e chaves mascarados. Também em JSON, em `/_boto/services.json`. Em development, o painel é livre; em production, fica atrás do `:auth` do projeto gateway (veja {{ '/guide/authentication/' | relative_url }}).
- **Monitor:** a aba Monitor do painel mostra a solution e cada serviço (rotas, erros, N+1, traces e runtime) a partir dos dados do `:telemetry` (veja {{ '/guide/telemetry/' | relative_url }}). Em development, os dados ficam em memória; em production, o gateway recebe os lotes em `/_boto/ingest` e os guarda no banco, com retenção.
- **Produção:** o gateway não monta os serviços em `production`: cada serviço roda separado, atrás do ingress, e o gateway só recebe os lotes do monitor e serve o painel.

```ruby
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :gateway, prefixes: { "users" => "/contas" }
end
```
{: data-file="apps/borda/config/plugins.rb" }

### Opções do plugin `:gateway`

- `prefixes:` troca o prefixo padrão `/<projeto>` de um serviço. Só vale em development.
- `panel:` liga ou desliga o `/_boto`. Padrão: ligado em development e em production.
- `retention:` quantos dias guardar em production, como `{ metrics:, traces: }`. Padrão: 7 dias para métricas e 3 para traces e erros. Só vale em production.
- `public_ingest:` `true` aceita lotes repassados por um endereço público. O padrão, `false`, mantém o `/_boto/ingest` restrito à rede interna.

### Gateway em development

- Os serviços montados em `/<projeto>` rodam no mesmo processo, como antes.
- O painel `/_boto` fica aberto.
- O monitor guarda os dados em memória: a última hora de métricas e, por serviço, até 500 traces e 200 erros. Os dados somem quando o processo reinicia.
- O agente de cada serviço entrega direto a este monitor, no mesmo processo. Sem `:telemetry` nos serviços, o monitor fica vazio.

### Gateway em production

Em production, o gateway não monta serviço nenhum. O tráfego fica no ingress, e o gateway faz duas coisas:

- `POST /_boto/ingest` recebe os lotes do agente. Cada lote traz `Authorization: Bearer <BOTO_MONITOR_TOKEN>` e vai comprimido em gzip. O gateway responde:
  - `202`: lote guardado;
  - `400`: JSON ou gzip inválido, ou lote fora do formato;
  - `401`: token ausente ou errado;
  - `405`: método diferente de `POST`;
  - `403`: o lote veio por um proxy que repassou um endereço público (`X-Forwarded-For` ou `Forwarded`); veja `public_ingest:` acima;
  - `413`: lote maior que 1 MiB depois de descomprimido;
  - `429`: já há 64 lotes em processamento; o agente descarta o lote.
- `GET /_boto` mostra o painel, e `GET /_boto/monitor/...` devolve os dados em JSON. Os dois ficam atrás do `:auth` do projeto.

`boto deploy prepare <gateway>` copia só o gateway: as refs dele só servem para rotear os serviços em development. Ele roda com `--processes` como qualquer serviço; os workers compartilham o banco.

O boot falha em production se faltar qualquer um destes:

- o plugin `:auth` em `config/plugins.rb`, que protege o painel;
- a variável `BOTO_MONITOR_TOKEN` no ambiente do gateway;
- o `:database`, que liga sozinho quando existe `config/database.yml`.

### Armazenamento

O monitor guarda os dados no banco do projeto gateway, pela `boto-rb-data`. As tabelas são `boto_monitor_*` (instâncias, séries por minuto, erros, grupos de N+1, traces e runtime). Elas vêm com a gem e são aplicadas sozinhas na primeira vez que o monitor é usado (o primeiro lote recebido ou a primeira consulta do painel), sem `boto db migrate`. A tabela de controle é `boto_monitor_schema_migrations`, separada da do projeto.

- **SQLite** é o padrão do template, em `config/database.yml`.
- **Postgres** usa o mesmo `config/database.yml` de qualquer projeto (veja a gem `boto-rb-data`). Com várias réplicas subindo juntas, só uma aplica as tabelas: a migração roda sob um advisory lock do Postgres.

### Retenção

A limpeza roda a cada hora, numa thread do gateway, e apaga o que passou da janela:

- séries por minuto e runtime: `retention: { metrics: }`;
- traces e erros: `retention: { traces: }`. Um erro conta pela última vez em que aconteceu. Os grupos de N+1 seguem a janela dos traces, também pela última vez.

### Painel

O painel tem duas abas:

- **Serviços:** a lista de serviços que o painel já mostrava.
- **Monitor:** a visão da solution e de cada serviço (rotas, erros, N+1, traces e runtime), para o período escolhido.

### N+1 e traces distribuídos

- **Aba N+1:** a visão Monitor de cada serviço tem uma aba N+1, ao lado de Erros. Ela tem uma linha por rota e consulta SQL: quantos requests tiveram a repetição, o maior número de repetições vistas num request, a última vez e um link para o trace do último request.
- **Selo na rota:** uma rota com N+1 no período escolhido mostra o selo "N+1".
- **Trace distribuído:** quando um span de um trace é uma chamada HTTP de saída para outro serviço da solution, o trace desse serviço fica pendurado abaixo do span, e assim por diante na cadeia. A busca para em 5 níveis, então um laço de chamadas (A chama B, B chama A) termina.

Os dados saem em JSON por `GET /_boto/monitor/services/<servico>/n_plus_ones.json`, com o mesmo parâmetro `period` das outras consultas. O endpoint de trace, `GET /_boto/monitor/services/<servico>/traces/<trace_id>.json`, passou a devolver os `children` do trace.

### Template

`boto add gateway` gera um projeto com:

- `config/plugins.rb`: `:health` e `:gateway`;
- `config/environments/production/plugins.rb`: o `:auth` do painel, com estratégia basic, e os usuários vindos de `PANEL_USERS` (pares `usuario:senha` separados por vírgula, como `PANEL_USERS=ana:secret1,bob:secret2`);
- `config/database.yml`, onde o monitor guarda os dados;
- `Dockerfile`, construído a partir da raiz da solution, como no webapi.

Em production, o gateway precisa de `PANEL_USERS` e `BOTO_MONITOR_TOKEN` no ambiente. A recomendação é manter o gateway na rede interna: os serviços alcançam o ingest, e só quem usa o monitor precisa alcançar o painel. Não publique `/_boto/ingest` num ingress público: aponte `BOTO_MONITOR_URL` para o endereço interno do gateway. A telemetria do navegador de um spa nunca vai para lá diretamente: o navegador envia ao próprio servidor do spa (`<base>_boto/rum`), que agrega e repassa ao ingest com o token (veja {{ '/guide/spa/' | relative_url }}).
