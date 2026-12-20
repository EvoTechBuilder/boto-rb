---
title: Variáveis de ambiente
parent: Referência
lang: pt-BR
permalink: /reference/environment/
nav_order: 4
---

# Variáveis de ambiente

As variáveis que o Boto lê do ambiente do processo, com o módulo que as lê, o padrão e o efeito. Elas valem para o processo inteiro; as variáveis do projeto ficam nos arquivos `.env*` dele.

| Variável | Lida por | Padrão | Descrição |
|---|---|---|---|
| `BOTO_PROJECT` | comandos com projeto: `run`, `test`, `check`, `openapi`, `db`, `generate`, `console`, `client`, `deploy prepare` | vazio | Projeto padrão desses comandos, fora da pasta de um projeto. Um projeto passado no comando ou a pasta em que você está vencem. |
| `BOTO_DISPATCHED` | o executável `boto` (`Boto::CLI::Dispatch`) e o `bin/boto` da solution | vazio | Definida quando o comando já roda pelo `bin/boto` da solution: o `boto` instalado como gem só repassa o comando a esse script quando ela está vazia. Não defina à mão. |
| `BOTO_ENV` | `Boto::Boot`; `boto run`, `console` e `db` | `production` no boot; `development` em `run`, `console` e `db` | Ambiente do projeto: escolhe `config/environments/<env>/`, o `.env.<env>` e as opções por ambiente. Só letras minúsculas, dígitos e `_`. `boto deploy` define `production` quando ela não existe. |
| `BOTO_HOST` | `boto run` | `127.0.0.1` | Endereço em que o `run` escuta. A opção `--host` vence. O dev container usa `0.0.0.0`. |
| `BOTO_PROCESSES` | `boto run` e `boto deploy` (contagem de processos); `boto check` (aviso de `:pubsub` em memória) | `1` no `run`; `auto` no `deploy` | Número de processos, `auto` (os núcleos, ou a cota de CPU do contêiner quando ela é menor) ou um inteiro positivo. A opção `--processes` vence. Com reload em `development`, fica em 1. |
| `BOTO_IO_TIMEOUT` | `boto run` e `boto deploy` (timeout de IO do servidor) | `30` | Segundos que um cliente pode ficar sem mandar bytes numa conexão (headers, corpo ou um keep-alive ocioso) antes de ser cortado. Número positivo. A opção `--io-timeout` vence. Um `heartbeat` de SSE igual ou acima dele é recusado no boot. |
| `BOTO_MONITOR_URL` | `:telemetry` (envio dos lotes); `boto check` (aviso) | nil | URL do management UI que recebe os lotes do agente (`<url>/ingest`). Sem ela, o agente não envia nada. Com ela, `BOTO_MONITOR_TOKEN` é obrigatório. |
| `BOTO_MONITOR_TOKEN` | `:telemetry` (token enviado em cada lote); `boto-rb-management-ui` (exigido em `production`); `boto run` (gera um por execução em `development` fora do loopback) | nil | Token de autenticação do ingest do management UI. Vazio conta como ausente. |
| `BOTO_MONITOR_INTERVAL` | `:telemetry` (`Delivery::Sender`) | `10` | Segundos entre os envios de lote ao management UI. Número; outro valor falha no boot. |
| `BOTO_MONITOR_RETENTION` | `boto-rb-management-ui` (`production`) | `7,3` | Dias guardados, como dois inteiros positivos `metrics,traces` (`7,3`). Outro valor falha no boot. |
| `BOTO_MONITOR_PUBLIC_INGEST` | `boto-rb-management-ui` (`production`) | não definida | `1` aceita lotes repassados por proxy público. Sem ela, o ingest os recusa com `403`. |
| `BOTO_MANAGEMENT_USERS` | `boto-rb-management-ui` (`production`) | nil | Usuários do Basic auth do painel e do monitor, como pares `nome:hash` separados por vírgula. O hash vem de `Boto::Security::Password`. Exigido em `production`. |
| `DATABASE_URL` | `boto-rb-management-ui` (`production`, o banco do monitor) | nil | Banco onde o management UI guarda os dados do monitor. Exigido em `production`. |
| `BOTO_MANAGEMENT_PORT` | `boto run` (o management UI ao lado da solution) | `3900` | Porta do management UI em `development`. |
| `BOTO_MANAGEMENT_URL` | escrita pelo `boto run` para o gateway e os projetos | não definida | Endereço do management UI na execução. O `GET /` do gateway mostra como `panel`. |
| `BOTO_MASTER_KEY` | `Boto::Boot` e `boto credentials` (`Boto::Credentials::KeySource`) | `config/master.key` | Chave das credentials criptografadas do projeto, 64 caracteres hex. Vence o `config/master.key`; é assim que um deploy, que não tem `master.key`, abre o `config/credentials.yml.enc`. Veja [Credentials]({{ '/guide/credentials/' | relative_url }}). |
| `BOTO_SECRET_KEY` | `:sessions` e o snapshot das views (`Boto::Security::SecretKey`); `boto run` (grava em `development`); `boto deploy` (recusa um projeto web sem ela) | não definida | Segredo do projeto, com pelo menos 32 bytes: as subchaves dele assinam os snapshots das views e criptografam as sessões. Obrigatória fora de `development`, onde o boot falha sem ela. Em `development`, sem ela, um segredo é gerado para cada processo, e o `boto run` grava um no `.env.development.local` de cada projeto web, para que reinícios mantenham as páginas válidas. Sem ela, o `secret_key` das credentials do projeto faz o papel dela. Gere uma com `ruby -rsecurerandom -e 'puts SecureRandom.hex(32)'`. |
| `BOTO_SKIP_ISOLATION` | `Boto::Boot` (checagem de isolamento) | não definida | `1` pula a checagem de isolamento no boot, com um aviso. Use só para depurar. |
| `PORT` | `boto run` (porta do serviço); `boto deploy` (porta de produção); `Boto::Boot` | `3000` | Porta do serviço. A opção `--port` do `run` vence. Pode ficar no `.env` do projeto, que o `run` lê. `0` pede uma porta livre. |
| `BOTO_BASE_PATH` | escrita pelo `boto run` para o Vite; lida pelo `vite.config.ts` do spa | `/` | Caminho base em que o spa é servido. Atrás do gateway, vale `/<projeto>/`. |
| `BOTO_HMR_PORT` | escrita pelo `boto run` para o Vite; lida pelo `vite.config.ts` do spa | porta padrão do Vite | Porta do HMR do spa. Só é definida atrás do gateway. |
| `BOTO_PROXY` | escrita pelo `boto run` para o Vite; lida pelo `vite.config.ts` do spa | `{}` | JSON com o proxy de dev do spa, como `{"/pedidos": "http://127.0.0.1:4101"}`, para as APIs referenciadas. |
| `VITE_BOTO_API_<REF>` | cliente TypeScript gerado em `src/api/<ref>/` (`import.meta.env`) | `"/<ref>"` | Base da URL da API `<ref>` no frontend. `<REF>` é o nome do projeto em maiúsculas. Você define no `.env` do spa. |

## Ordem dos arquivos `.env` do projeto

As variáveis do projeto vêm dos arquivos `.env*` da pasta dele. Quando uma variável aparece em mais de um, vale o arquivo de maior prioridade, nesta ordem:

1. `.env.<env>.local`
2. `.env.local`
3. `.env.<env>`
4. `.env`

Em `development`, fora do loopback, o `boto run` só gera um `BOTO_MONITOR_TOKEN` quando nenhum desses arquivos (nem o ambiente do processo) já define a variável.

## Variáveis que não são de ambiente

Os nomes `BOTO_GEM_PREFIX`, `BOTO_LENGTH` e `BOTO_RUN_SOURCE` aparecem no código, mas são constantes internas, não variáveis que você define. O `BOTO_ENV=production` do `Dockerfile` do gateway é uma variável comum, definida na imagem.
