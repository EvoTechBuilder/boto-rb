---
title: Frontend (spa)
parent: Guia
lang: pt-BR
permalink: /guide/spa/
nav_order: 16
---

# Frontend (spa)

O template `spa` cria um frontend em React com Vite e TypeScript, ao lado das APIs da solution. Esta página cobre o que ele gera, como o `boto run` sobe o Vite com o proxy para as APIs, o cliente TypeScript tipado que o Boto escreve a partir do OpenAPI, a leitura de eventos em tempo real, a telemetria do navegador e o deploy.

## Criando e referenciando APIs

```bash
boto add spa painel --refs pedidos
```

Um spa só referencia projetos HTTP, nunca `library` nem gateway. Ele não tem as pastas Ruby de código (`endpoints/`, `models/` e as demais): só o frontend. Em solution com `Gemfile.projects`, ele ganha um `Gemfile` e um grupo próprio no `Gemfile.projects`, gerado a partir da lista de gems do projeto. Ao final, o comando pede `npm install` na pasta do projeto.

## O que o template gera

Dentro da pasta do projeto (por exemplo `apps/painel/`):

- `package.json`: scripts `dev` (`vite`), `build` (`tsc -b && vite build`) e `preview`. As dependências são React, `react-dom` e `web-vitals`; as de desenvolvimento são Vite, `@vitejs/plugin-react`, TypeScript, os tipos do React e o `@types/node`. As versões são fixas, sem `^`.
- `vite.config.ts`: lê do ambiente o caminho base (`BOTO_BASE_PATH`), a porta do HMR (`BOTO_HMR_PORT`) e o mapa de proxy (`BOTO_PROXY`), que o `boto run` define. Fora do `boto run`, o app roda sozinho, na própria porta, sem proxy.
- `tsconfig.json`, que aponta para o `tsconfig.app.json` (o código de `src/`) e o `tsconfig.node.json` (o `vite.config.ts`, com os tipos do Node): o `tsc -b` checa os dois, então um erro no `vite.config.ts` também quebra o build.
- `index.html`.
- `src/main.tsx`: chama `startTelemetry()` antes de montar o `App`.
- `src/App.tsx`: um componente inicial, para você substituir.
- `config/plugins.rb`: o servidor do spa, com `:health` (`GET /health/live` e `GET /health/ready`) e `:telemetry, browser: {}`. Veja a seção de telemetria abaixo.
- `Dockerfile`, `.env.example`, `.gitignore` (ignora `node_modules/`, `dist/` e `*.tsbuildinfo`).
- `README.md`, com os comandos do projeto.

O Boto também escreve, a partir das APIs referenciadas, a pasta `src/api/`, que é explicada na seção seguinte. Ela não existe no template: quem a escreve é o próprio Boto, e só ele.

## Rodando com `boto run`

```bash
boto run painel
```

Em development, com um processo só, o `boto run` sobe um servidor Vite para cada spa. O Vite recebe o mapa de proxy: cada API referenciada vira um prefixo, como `/pedidos`, apontando para a porta em que a API está escutando. O cliente gerado chama `/pedidos/...`, o Vite remove o prefixo e encaminha a chamada à API. Como a página e as APIs respondem pela mesma origem no dev, não há CORS.

O Vite também põe o prefixo na frente do `path` de cada `Set-Cookie` que a API devolve: um cookie com `path=/auth` volta ao navegador como `path=/pedidos/auth`, o caminho que o cliente chama. Um spa gerado antes ganha isso copiando o `prefixCookiePath` e o `configure` do `proxyFor` do `vite.config.ts` que o `boto add spa` gera hoje.

Atrás de um gateway, a página fica em `/<nome>/` e o HMR conecta direto na porta do Vite. Sem gateway, o spa responde na própria porta.

Fora de development, ou com mais de um processo, o `boto run` não sobe o Vite e avisa que o frontend não foi iniciado. Sem `node_modules` ou sem `npm`, o Vite não sobe e o `boto run` avisa com o motivo. As APIs seguem no ar.

## Cliente TypeScript tipado

Para cada API referenciada, o Boto escreve em `src/api/<ref>/` dois arquivos:

- `types.ts`: os tipos dos schemas do OpenAPI da API;
- `client.ts`: um cliente com uma função por operação, tipado pelo contrato. O cliente exporta uma constante com o nome da API:

```ts
import { pedidos } from "./api/pedidos/client";
```

A base do cliente é `/<ref>`, o mesmo prefixo do proxy do Vite. Uma variável de build `VITE_BOTO_API_<REF>` (por exemplo `VITE_BOTO_API_PEDIDOS`) troca essa base, para quando a API fica em outra origem. O `createClient` aceita `headers`, um objeto ou uma função que devolve os cabeçalhos, para mandar um token, por exemplo.

Uma operação cujo endpoint tem [`redirects`]({{ '/guide/endpoints/' | relative_url }}#redirect) não segue o redirect: devolve `{ redirect }`. O navegador esconde o `Location` de um redirect que ele não segue, então ali o `redirect` é `null`: a chamada só sabe que o servidor redirecionou. Fora do navegador (Node, testes), ele traz o `Location`.

Dois pontos importam:

- **Nunca edite `src/api/` à mão.** A pasta é escrita só pelo Boto e é comparada a cada build. Quando o contrato de uma API muda, o build do frontend quebra onde o cliente deixou de bater com os tipos. Depois de uma mudança no contrato, rode `boto client` de novo.
- **Referência removida:** quando você tira uma ref do Botofile, a pasta `src/api/<ref>/` antiga é apagada na próxima escrita. A pasta `src/api/boto/` nunca é apagada por isso.

### `boto client`

```bash
boto client painel           # escreve o cliente do spa painel
boto client                  # todos os spas (ou o BOTO_PROJECT)
boto client painel --check   # só compara
```

Sem `--check`, o comando escreve os arquivos. Com `--check`, ele não escreve nada: lista os arquivos desatualizados e sai com código 1 quando há algum, o que serve de passo de CI. O `boto check` também falha quando o cliente de um spa está desatualizado.

Além de `src/api/<ref>/`, o `boto client` escreve três arquivos compartilhados por todos os spas:

- `src/api/boto/telemetry.ts`: o agente de telemetria do navegador (seção abaixo);
- `src/api/boto/events.ts`: o leitor de eventos em tempo real;
- `src/api/boto/sockets.ts`: o cliente WebSocket;
- `public/.boto/operations.json`: a lista das operações conhecidas, no formato `<ref>.<operationId>`. O servidor do spa usa a lista para aceitar só as operações que existem, e descarta o resto.

## Eventos em tempo real (SSE)

Uma operação que devolve um stream de server-sent events (declarada no endpoint com `events`, veja {{ '/guide/real-time/' | relative_url }}) não ganha um método de requisição comum. Ela ganha um `subscribe`, que recebe os parâmetros de caminho e de query (nunca o corpo), um objeto de handlers e opções. Na forma geral:

```ts
const subscription = <ref>.<operacao>.subscribe(
  parametros,
  { <evento>: (data) => console.log(data) },
  { signal: controller.signal },
);

subscription.stop(); // encerra a conexão
```

- Cada handler é opcional e corresponde a um nome de evento; o dado chega tipado pelo schema desse evento.
- As opções são `signal`, `lastEventId`, `onOpen` e `onReconnect`.
- O `subscribe` devolve `stop()`, o `lastEventId` recebido e `done`, uma promise que resolve quando o stream termina.

A leitura fica em `src/api/boto/events.ts`. Ele reconecta com backoff quando a conexão cai, retoma do último `id` recebido (com `Last-Event-ID`) e para no evento `boto.end`, que o servidor manda ao fim do stream. Quando o servidor recusa a conexão com um status que não se recupera, a promise `done` é rejeitada com um `EventStreamError`, que traz `status` e `problem`.

O console do [exemplo helpdesk](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/helpdesk) lê assim a fila dos atendentes e a conversa aberta.

## WebSocket

Uma operação declarada com `socket` (veja o [guia de tempo real]({{ '/guide/real-time/' | relative_url }})) ganha um `connect`, com os parâmetros de caminho e de query, os handlers do que o servidor manda e opções:

```ts
const live = <ref>.<operacao>.connect(
  parametros,
  { <evento>: (data) => console.log(data) },
  { signal: controller.signal, onInvalid: ({ event, errors }) => console.warn(event, errors) },
);

live.send("<evento>", data); // tipado por evento; false se a conexão não está aberta
live.stop();
```

- As opções são `signal`, `onOpen`, `onReconnect` e `onInvalid` (o servidor recusou uma mensagem sua, e a conexão continua).
- O `connect` devolve `send`, `stop()` e `done`, uma promise que resolve quando o servidor encerra a conversa.
- O único header que um WebSocket leva é o `Authorization: Bearer`. Com qualquer outro header no cliente, `done` é rejeitada com um erro que diz o nome dele.

A leitura fica em `src/api/boto/sockets.ts` e reconecta com backoff. O navegador esconde o status de uma conexão recusada, então o cliente consulta a mesma URL com um `GET` comum: um 401, 403 ou 422 rejeita `done` com um `SocketError`, que traz `status` e `problem`. Um 404 levantado dentro do `call` não aparece ali (esse `GET` recebe antes um 426), então o cliente continua tentando.

Um spa gerado antes precisa destas duas linhas no proxy do `vite.config.ts`:

```ts
ws: true,
rewriteWsOrigin: true,
```
{: data-file="apps/painel/vite.config.ts" }

## Telemetria do navegador

O `main.tsx` gerado chama `startTelemetry()` antes de montar a página. O agente, em `src/api/boto/telemetry.ts`, envia ao servidor do spa:

- os Web Vitals (LCP, INP, CLS, FCP e TTFB, medidos com a `web-vitals`);
- os erros de JavaScript, com a origem e o stack;
- a latência de cada chamada feita pelo cliente gerado, com o `traceparent` quando a amostragem escolhe a chamada.

O agente só liga quando a página traz `<meta name="boto-telemetry">`, com o endpoint e as taxas de amostragem. O servidor do spa põe essa tag no HTML. Em development, sem a tag, o agente lê as mesmas configurações em `<base>_boto/telemetry.json`, que o `boto run` serve; um 404 nessa rota quer dizer desligado. Sem a tag e sem esse arquivo, `startTelemetry()` não faz nada.

- `setRoute(route)` diz a qual rota da página as medidas pertencem; a sua aplicação chama essa função quando a rota muda.
- `recordCall` e `traceHeaders` são usados pelo cliente gerado; você não precisa chamá-las.
- Os eventos ficam numa fila de até 200 e são enviados a cada 30 segundos, em lote. A fila é enviada antes de a rota mudar, para que nenhum evento caia na página seguinte.

Os eventos chegam em `POST <base>_boto/rum`, no próprio servidor do spa. O servidor filtra a origem, limita o tamanho e a taxa por IP, mascara tokens, e-mails e números longos, e só aceita nomes de operação que estão em `operations.json`. Depois agrega e repassa ao management UI, com o token do monitor (veja {{ '/guide/running/' | relative_url }}). O navegador nunca fala com o management UI direto. Em development, com o management UI no bundle, os mesmos beacons passam pelo proxy do `boto run` até o management UI (`/spas/<nome>/rum`).

As configurações ficam em `config/plugins.rb` do spa, no `:telemetry`:

```ruby
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :telemetry, browser: {}
end
```

As opções do `browser:` (amostragem da página e dos traces) são as que o plugin lê na gem `boto-rb-telemetry`. Com `browser: { sample: 1.0 }` em production, `boto check` avisa.

## Deploy

O `Dockerfile` do spa tem três estágios, construídos a partir da raiz da solution:

1. **prepare** (Ruby): roda `boto deploy prepare <spa>`, que copia o projeto e as refs dele, com o `src/api/` do momento da cópia.
2. **assets** (Node 22): roda `npm ci` e `npm run build`. Por isso o `package-lock.json` precisa estar commitado: o `npm ci` falha se ele não bater com o `package.json`.
3. **imagem final** (Ruby): roda `bundle exec boto deploy`, com `BOTO_ENV=production`, como usuário sem privilégios. Copia o `dist/` gerado no estágio anterior para dentro do projeto.

Em produção, o `boto deploy` serve o `dist/` como um serviço, com os plugins de `config/plugins.rb` na frente (o health e o telemetry do navegador). Um spa vai sozinho, sem as refs dele: a cópia do `boto deploy prepare` leva o `src/api/` como estava na hora da cópia.

Consulte {{ '/guide/deploy/' | relative_url }} para o restante do deploy da solution.
