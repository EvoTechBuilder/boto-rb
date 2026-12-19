---
title: Rodando a solution
parent: Guia
lang: pt-BR
permalink: /guide/running/
nav_order: 18
---

# Rodando a solution

O `boto run` sobe os serviços HTTP da solution. Sem argumento, sobe todos a partir da porta 3000; com um projeto, só ele. Esta página cobre o comportamento do processo, as portas, o gateway, que junta a solution numa porta só, e o management UI, que tem o painel e o monitor.

```bash
boto run                     # todos os serviços HTTP, a partir da porta 3000
boto run pedidos --port 4000 # só um projeto
```

- **Ambiente:** o `boto run` sobe com `BOTO_ENV=development`. Fora dele, o padrão é `production`.
- **Reload automático:** em development, o primeiro request depois de salvar um arquivo em `src/endpoints/`, `src/schemas/`, `src/operations/`, `src/models/` ou `config/` já usa o código novo, sem reiniciar o processo. Se o código novo não carregar, a resposta é um `500` com o erro, e o servidor segue de pé até a correção. `--no-reload` desliga. Mudanças no `Gemfile`, ou no `Botofile` que adicionam ou removem projetos, pedem reiniciar.
- **Graceful shutdown:** no `SIGTERM` ou `SIGINT`, o readiness passa a responder `503`. Depois de `--drain-delay`, o servidor para de aceitar conexões e espera até `--shutdown-timeout` segundos (25 por padrão) pelos requests em andamento.
- **Portas:** cada projeto pode fixar a própria porta com `PORT` no `.env` da pasta dele (`apps/catalogo/.env`). `PORT=0` pede uma porta livre. Sem `PORT`, a porta segue a sequência a partir de `--port`, pulando as fixas. A `PORT` do processo e a do `.env` da raiz não contam aqui, porque valeriam para todos os projetos. No `app.env`, `PORT` sempre traz a porta em que o projeto está escutando.
- **Host:** o `boto run` escuta em `127.0.0.1`; `--host` ou `BOTO_HOST` trocam (o dev container usa `BOTO_HOST=0.0.0.0`, para as portas encaminhadas alcançarem o servidor).

## Gateway

Com um projeto gateway (gem `boto-rb-gateway`, que o `boto add gateway` grava no Gemfile do projeto), a solution inteira responde numa porta só:

```bash
boto add gateway borda --refs catalogo,users
boto run
```

```
Gateway borda on http://127.0.0.1:3000
  catalogo  http://127.0.0.1:3000/catalogo   http://127.0.0.1:4101
  users     http://127.0.0.1:3000/users      http://127.0.0.1:53817 (random)
  management-ui  http://127.0.0.1:3900
```

A linha `management-ui` aparece quando a gem está no bundle (veja [O management UI](#o-management-ui)).

- **Um prefixo por serviço:** `GET /catalogo/products/1` chega ao `catalogo` como `GET /products/1`. Os serviços rodam no mesmo processo do gateway, sem proxy, e os endpoints não mudam nada.
- **Porta própria também:** cada serviço segue respondendo na porta dele (a `PORT` do projeto ou uma livre), com o mesmo app.
- **Plugins:** `:cors` e `:hosts` do gateway valem para tudo o que passa por ele; os plugins de cada serviço continuam valendo dentro do serviço.
- **OpenAPI e Swagger:** o documento de um serviço montado ganha `servers: [{ url: "/catalogo" }]`, e o Swagger em `/catalogo/docs` chama as rotas com o prefixo.
- **Status em `GET /`:** responde `{"status":"up"}`. Quando o `boto run` também tem o management UI, a resposta traz `"panel"` com o endereço dele, para o link do painel ficar a um request de distância.

```ruby
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :gateway, prefixes: { "users" => "/contas" }
end
```
{: data-file="apps/borda/config/plugins.rb" }

### Opções do plugin `:gateway`

- `prefixes:` troca o prefixo padrão `/<projeto>` de um serviço. Só vale em development.

As opções do monitor e do painel (`retention:`, `panel:` e `public_ingest:`) foram para o management UI. Passá-las ao `:gateway` falha no boot.

### Gateway em development

- Os serviços montados em `/<projeto>` rodam no mesmo processo, como antes.
- O gateway não guarda telemetria: o agente de cada serviço entrega os lotes ao management UI, que roda ao lado da solution.

### Gateway em production

Em production, o gateway não monta serviço nenhum. O tráfego fica no ingress, e cada serviço roda separado, como deploy próprio. O gateway não precisa de variáveis, de banco nem de `:auth`: o `GET /` responde o status, e o painel e o monitor são do management UI.

`boto deploy prepare <gateway>` copia só o gateway: as refs dele só servem para rotear os serviços em development.

## O management UI

O management UI é a gem `boto-rb-management-ui`: o painel dos serviços da solution e o monitor, numa porta própria. Ele é um companion do `boto run` em development, e um serviço próprio em production.

### Em development

Adicione a gem ao Gemfile da raiz da solution e rode `boto bundle`:

```ruby
gem "boto-rb-management-ui"
```

O `boto run` (ou o `bin/dev`) sobe então o management UI ao lado dos serviços, na porta de `BOTO_MANAGEMENT_PORT` (`3900` por padrão), com o painel em `/`. Em development não há login, e os dados ficam em memória: a última hora de métricas e, por serviço, até 500 traces e 200 erros. Os dados somem quando o processo reinicia.

Sem a gem, o `boto run` avisa quando um serviço usa `:telemetry`, porque nada é monitorado nesse caso.

### Abas do painel

As abas mostram só o que a execução tem:

- **Serviços:** sempre. Cada serviço é um accordion, fechado a menos que o health falhe, com o prefixo, a porta, o health (chamado no mesmo processo), as rotas (num projeto web, também as páginas, com o selo `page`), os links do OpenAPI e do Swagger, e as variáveis da solution e de cada projeto, com senhas, tokens e chaves mascarados. Um spa servido pelo Vite aparece com o selo `spa`, a porta e se o Vite responde, sem rotas nem OpenAPI. Também em JSON, em `/services.json`.
- **Gateway:** só com um projeto gateway. Mostra a tabela de montagem do gateway: o prefixo, o tipo (serviço ou spa), o alvo, a porta, o endereço e o health de cada entrada.
- **Monitor:** só quando um serviço usa `:telemetry`. Mostra a solution e cada serviço no período escolhido. Um serviço tem as rotas, os erros, os traces e o runtime; um serviço com `:database` também tem a aba N+1, um com `streams` tem os streams, e um spa tem as páginas, os erros de JavaScript, as APIs, os traces e o runtime.

### Em production

O management UI é um serviço próprio, sem projeto próprio. Ele precisa da gem no bundle e é preparado e servido como qualquer serviço:

```bash
boto deploy prepare management-ui --out DIR
```

Depois, em `DIR`, o `boto deploy` com `BOTO_PROJECT=management-ui` sobe o serviço: ele escuta em todas as interfaces, na porta da variável `PORT`, sem reload.

O boot falha em production se faltar qualquer uma destas variáveis:

- `BOTO_MONITOR_TOKEN`: o token que os agentes enviam em `Authorization: Bearer`. O ingest recusa lotes sem ele.
- `DATABASE_URL`: o banco onde o monitor guarda os dados (SQLite ou Postgres, veja [Armazenamento](#armazenamento)).
- `BOTO_MANAGEMENT_USERS`: os usuários do painel, como pares `nome:hash` separados por vírgula. O hash vem de `Boto::Security::Password.hash(senha)`, então a senha em si nunca entra na variável.

São opcionais:

- `BOTO_MONITOR_RETENTION`: dias guardados para métricas e traces, como `metrics,traces`. Padrão: `7,3`. Veja [Retenção](#retenção).
- `BOTO_MONITOR_PUBLIC_INGEST=1`: aceita lotes repassados por um proxy público. Sem ela, o ingest os recusa (veja os status abaixo).

Em production, tudo fica atrás do Basic auth com os usuários de `BOTO_MANAGEMENT_USERS`, exceto `/ingest`, que usa o token do monitor. Depois de 10 senhas erradas num minuto, um cliente recebe `429` com `Retry-After` até o minuto acabar, antes de a senha ser conferida de novo. O cliente é o IP da requisição, ou o salto do `X-Forwarded-For` quando ela chega por uma rede privada (o ingress). A contagem fica em cada processo.

Cada serviço envia os lotes ao management UI com `BOTO_MONITOR_URL` (o endereço do management UI) e o mesmo `BOTO_MONITOR_TOKEN`. A recomendação é manter o management UI na rede interna: os serviços alcançam o ingest, e só quem usa o monitor alcança o painel. Não publique `/ingest` num ingress público. A telemetria do navegador de um spa nunca vai para lá diretamente: o navegador envia ao próprio servidor do spa (`<base>_boto/rum`), que agrega e repassa ao ingest com o token (veja {{ '/guide/spa/' | relative_url }}).

O ingest responde a cada lote com:

- `202`: lote guardado;
- `400`: JSON ou gzip inválido, ou lote fora do formato;
- `401`: token ausente ou errado;
- `405`: método diferente de `POST`;
- `403`: o lote veio por um proxy que repassou um endereço público (`X-Forwarded-For` ou `Forwarded`); veja `BOTO_MONITOR_PUBLIC_INGEST` acima;
- `413`: lote maior que 1 MiB depois de descomprimido;
- `429`: já há 64 lotes em processamento; o agente descarta o lote.

### Armazenamento

O monitor guarda os dados no banco de `DATABASE_URL`, pela `boto-rb-data`. As tabelas são `boto_monitor_*` (instâncias, séries por minuto, erros, grupos de N+1, traces e runtime). Elas vêm com a gem e são aplicadas sozinhas na primeira vez que o monitor é usado (o primeiro lote recebido ou a primeira consulta do painel), sem `boto db migrate`. A tabela de controle é `boto_monitor_schema_migrations`.

- **SQLite** e **Postgres** são aceitos em `DATABASE_URL` (veja a gem `boto-rb-data`). Com várias réplicas subindo juntas, só uma aplica as tabelas: a migração roda sob um advisory lock do Postgres.

### Retenção

Em production, a limpeza roda a cada hora, numa thread do management UI, e apaga o que passou da janela:

- séries por minuto e runtime: os dias de métricas de `BOTO_MONITOR_RETENTION`;
- traces e erros: os dias de traces de `BOTO_MONITOR_RETENTION`. Um erro conta pela última vez em que aconteceu. Os grupos de N+1 seguem a janela dos traces, também pela última vez.

### N+1 e traces distribuídos

- **Aba N+1:** a visão Monitor de cada serviço tem uma aba N+1, ao lado de Erros. Ela tem uma linha por rota e consulta SQL: quantos requests tiveram a repetição, o maior número de repetições vistas num request, a última vez e um link para o trace do último request.
- **Selo na rota:** uma rota com N+1 no período escolhido mostra o selo "N+1".
- **Trace distribuído:** quando um span de um trace é uma chamada HTTP de saída para outro serviço da solution, o trace desse serviço fica pendurado abaixo do span, e assim por diante na cadeia. A busca para em 5 níveis, então um laço de chamadas (A chama B, B chama A) termina.

Os dados saem em JSON por `GET /monitor/services/<servico>/n_plus_ones.json`, com o mesmo parâmetro `period` das outras consultas. O endpoint de trace, `GET /monitor/services/<servico>/traces/<trace_id>.json`, devolve os `children` do trace. Em production, esses caminhos ficam atrás do Basic auth.

## Template

`boto add gateway` gera um projeto com:

- `config/app.rb`: as configurações de todos os ambientes (por enquanto, nenhuma);
- `config/plugins.rb`: `:health` e `:gateway`;
- `Dockerfile`, construído a partir da raiz da solution, como no webapi.

O gateway não gera `:auth` nem `config/database.yml`: quem guarda o login do painel e o banco é o management UI.
