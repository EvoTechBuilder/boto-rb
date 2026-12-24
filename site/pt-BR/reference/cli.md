---
title: CLI
parent: Referência
lang: pt-BR
permalink: /reference/cli/
nav_order: 1
---

# CLI

Cada comando do `boto`, com a sinopse, o que faz e as opções que o código aceita. Na coluna de padrão, `—` quer dizer que a opção não tem valor padrão.

## Opções globais

| Flag | Padrão | Descrição |
|---|---|---|
| `-h`, `--help` | — | Mostra a ajuda geral. Com um comando antes (`boto new -h`), mostra a ajuda dele e não executa nada. |
| `-v`, `--version` | — | Mostra a versão do CLI e do Ruby. |

`boto help <comando>` mostra as opções de um comando, e `boto g` é o atalho de `boto generate`.

O `boto` roda de qualquer pasta da solution: ele procura o `Botofile` na pasta atual e nas de cima. Nos comandos que recebem projeto (`run`, `test`, `check`, `openapi`, `db`, `generate`, `console`, `client`, `deploy prepare`), o projeto padrão é o da pasta em que você está e, fora da pasta de um projeto, o da variável `BOTO_PROJECT`. Um projeto passado no comando vence. Caminhos relativos nos argumentos (`openapi -o`, `deploy prepare --out`) partem da pasta onde o comando foi digitado. Dentro de uma solution, o `boto` instalado como gem repassa o comando ao `bin/boto` da solution, que roda a versão do framework do `Gemfile.lock` dela. Veja [Variáveis de ambiente]({{ '/reference/environment/' | relative_url }}).

## `boto new`

Sinopse: `boto new <nome> [--database DRIVER] [--dev-container]`

Cria a solution `<nome>`, com Botofile, Gemfile, `bin/`, `.dockerignore` e `.rubocop.yml`. O `.rubocop.yml` herda o estilo do Boto da `boto-rb-cli`, e o Gemfile ganha o RuboCop no grupo `development` e `test`. Não existe projeto avulso: o próximo passo é `boto add`.

| Flag | Padrão | Descrição |
|---|---|---|
| `--database DRIVER` | `sqlite` | Driver do banco: `postgres` ou `sqlite`. Outro valor é recusado. |
| `--dev-container` | desligado | Gera `.devcontainer/` com a imagem `ruby`. Com `postgres`, também um `compose.yaml` com o banco. |

## `boto add`

Sinopse: `boto add <template> <nome> [--refs a,b] [--css tailwind]`

Adiciona um projeto à solution: gera a pasta a partir do template, acrescenta a declaração ao Botofile e atualiza o `Gemfile.projects`. Os templates aceitos aparecem na ajuda (`boto help add`). `microservice` e `worker` ainda não têm arquivos e são recusados. Em `spa`, o comando também gera o cliente dos refs e pede `npm install` ao final. Em `web`, gera o endpoint `home` e a view `home` com o template, o layout, as pastas `_components/` e `_layouts/` e os plugins `:health`, `:hosts`, `:sessions`, `:csrf` e `:secure_headers` em `config/plugins.rb`.

| Flag | Padrão | Descrição |
|---|---|---|
| `--refs a,b` | nenhum | Projetos que o novo projeto referencia, separados por vírgula. Todos precisam existir na solution. |
| `--css tailwind` | nenhum | Ferramenta de CSS do template `web`: acrescenta a gem `tailwindcss-ruby` e um `application.css` com os imports do Tailwind 4. Só para `web`; outro template recusa. |

## `boto bundle`

Sinopse: `boto bundle [argumentos do bundler]`

Regenera o `Gemfile.projects` a partir dos Gemfiles dos projetos e roda `bundle`. Recusa conflito entre dois Gemfiles e diz a linha e o arquivo. Os argumentos vão para o `bundle` sem mudança.

| Flag | Padrão | Descrição |
|---|---|---|
| `[argumentos]` | `install` | Repassados ao `bundle`. Sem nenhum, roda `bundle install`. |

## `boto ref`

Sinopse: `boto ref <projeto> <referência>`

Acrescenta a referência ao projeto no Botofile. O Botofile editado é validado antes de gravar, então uma referência inválida ou um ciclo nunca chega ao arquivo. Não tem opções.

## `boto graph`

Sinopse: `boto graph`

Mostra a solution e cada projeto com o template, na ordem topológica, com as referências de cada um. Não tem opções.

## `boto check`

Sinopse: `boto check [projeto]`

Confere o isolamento (um projeto só usa os projetos que referencia), o `Gemfile.projects` desatualizado, as gems dos plugins declarados, o cliente de cada spa, o `:telemetry` sem `BOTO_MONITOR_URL` e um `Gemfile.lock` dentro de um projeto (só o da raiz é lido). Problemas de isolamento, de Gemfile, de gems de plugin, de cliente desatualizado e de camada de view falham com saída `1`; os avisos saem no stderr e não falham. Sem projeto, confere todos (ou o de `BOTO_PROJECT`).

Avisa também, sem falhar, sobre um `config/master.key` que o git não ignora ou que está no índice, e sobre um `config/credentials.yml.enc` que não abre com a chave local.

Também checa o storage (`config/storage.yml`, proposta 0070). Falha, com status de saída `1`, quando o arquivo está num projeto `library` ou `spa`, quando o `service` de um serviço é uma gem que o Gemfile do projeto não declara (`S3` sem a `boto-rb-storage-s3`, com o nome da gem) e quando o `app.storage` cita um serviço que o arquivo não declara, em qualquer ambiente. Avisa, sem falhar, quando um model tem um campo `Boto::Attachment` e o projeto não tem `config/storage.yml`, quando falta o `app.storage`, quando o `production` usa um `Disk` (os arquivos ficam num contêiner só) ou um `Memory` (os arquivos se perdem no restart), quando o `root` de um `Disk` está dentro da solution e o git não o ignora, e quando `access_key_id` ou `secret_access_key` vêm com valor literal no `config/storage.yml` em vez das credentials (arquivo e linha).

Avisa também, sem falhar, sobre `Sequel` usado diretamente no código de um projeto (`src/` e `db/migrations/`, um aviso por linha), e sobre MySQL (`mysql://`, `mysql2://`, `trilogy://` ou `adapter: mysql`, `mysql2`, `trilogy`) no `config/database.yml`. O Boto 3.0 troca o Sequel pelo `Boto::Orm`, da `boto-rb-data`, e suporta só SQLite e PostgreSQL (proposta 0071).

Também avisa, sem falhar, sobre um `time_zone` sem `database:` num fuso com horário de verão, e sobre um `Boto::LocalTime` no código de um projeto quando o Botofile não tem `time_zone` (veja [Datas e fusos]({{ '/guide/time-zones/' | relative_url }})).

Também avisa, sem falhar, num projeto com o plugin `:database`, sobre um campo obrigatório cuja coluna aceita `NULL`: o schema é mais frouxo que o model, então as leituras conferem o campo em cada linha. A mensagem sugere `null: false` numa migration.

Em um projeto HTTP, avisa também, sem falhar, sobre um cookie que um endpoint usa com `get_cookie`, `set_cookie` ou `delete_cookie` e não declara, com arquivo e linha, e sobre um `post`, `put`, `patch` ou `delete` que lê um cookie em um projeto sem `:csrf` quando nenhum `sets_cookie` desse cookie tem `same_site: :strict`, e sobre um endpoint com `body Schema, form: true` em um projeto com `:sessions` e sem `:csrf`, ou com `skip :csrf`.

Em um projeto `web`, falha com saída `1` quando uma view ou um componente alcança uma operation, um repository ou um model (o problema `view_layer`, com arquivo e linha): a view lê os dados pelo endpoint dela, com `call_endpoint`, e um componente pelo `source` ou pelo `call_endpoint`. Falha também quando um layout pede ao `asset_path` um nome que o `src/assets/` não serve, com arquivo e linha. Avisa também, sem falhar, sobre: uma view cujo endpoint não tem rota; uma view sem o endpoint ao lado dela em `endpoints/`; um template em `views/` que nenhuma view renderiza; uma leitura que o navegador não roda, com arquivo e linha; um `client def` fora do subconjunto do navegador; uma classe do Tailwind montada por interpolação; um estado com nome de segredo; uma view ou um componente com `subscribe` em um projeto sem `:pubsub`; e um arquivo no primeiro nível de `src/assets/` que não é servido.

Em um projeto `web`, lista também os kits de UI que o Gemfile do projeto declara, numa linha informativa (`ui kits: acme (boto-ui-acme, prefix ui)`). Falha com saída `1` quando o registro do projeto recusa o que o boot também recusa: uma view sem template, um componente sem seletor, ou um seletor que se repete entre o projeto e um kit, ou entre dois kits.

Em um projeto com `:oidc`, avisa, sem falhar, sobre cada opção de um provedor que funciona mas enfraquece o login (`pkce: false`, um `leeway` acima de 5 minutos, `allow_http: true` fora de development...), com o nome do provedor e o motivo. O boot imprime as mesmas linhas. Em um projeto `web`, avisa também sobre um `<form>` cuja action é a rota de login (`/login/...`): o `form-action 'self'` bloqueia o redirect para o provedor, então o login começa por um link. Veja [OpenID Connect]({{ '/guide/oidc/' | relative_url }}).

A configuração é conferida como produção, que não lê os `.env` do desenvolvedor. Um `config/plugins.rb` que lê uma chave com `plugin.env.fetch("CORP_ISSUER")`, e só a tem no `.env.development.local`, é conferido com o valor dos `.env` de development do projeto, depois da solution, e um aviso cita as chaves: a produção precisa defini-las. Uma chave que não está em nenhum falha, com a dica de defini-la ou lê-la num lambda (`-> { plugin.env.fetch("KEY") }`) onde a opção aceita um.

Também avisa, sem falhar, sobre quatro configurações de produção que deixam uma requisição viver tempo demais ou contar pouco: um `:sessions` sem `expire_after:` nem `max_age:` (a sessão nunca vence; veja [Plugins e opções]({{ '/reference/plugins/' | relative_url }}#sessions)); um `:rate_limit` com o store em memória, que conta à parte em cada processo; uma estratégia `authenticate :signature` sem `tolerance:`, que aceita uma requisição capturada para sempre; e uma estratégia `:jwt` sem `issuer:` ou `audience:`, que deixa essas claims sem conferência. Cada aviso cita o projeto, e a estratégia quando ele é sobre uma.

Não tem opções.

## `boto client`

Sinopse: `boto client [projeto] [--check]`

Escreve, em cada spa, o cliente TypeScript tipado a partir do OpenAPI das APIs referenciadas, em `src/api/<ref>/`, junto com o agente de telemetria (`src/api/boto/telemetry.ts`), o leitor de SSE (`src/api/boto/events.ts`) e `public/.boto/operations.json`. Sem projeto, faz todos os spas (ou o de `BOTO_PROJECT`).

| Flag | Padrão | Descrição |
|---|---|---|
| `--check` | desligado | Só compara: lista os arquivos desatualizados e sai com `1` se houver algum. Não escreve nada. |

## `boto credentials`

Sinopse: `boto credentials <edit|show> [projeto]`

Edita ou mostra as credentials criptografadas de um projeto, em `config/credentials.yml.enc` (veja [Credentials]({{ '/guide/credentials/' | relative_url }})). O `edit` decifra o arquivo num arquivo temporário com permissão `0600`, fora da solution, abre o `$VISUAL` ou o `$EDITOR` e criptografa o texto de novo quando o editor fecha. YAML inválido não é gravado: num terminal, o comando oferece reabrir o editor sobre o mesmo texto. O primeiro `edit` cria o `config/master.key` (permissão `0600`) e um modelo comentado. O `show` imprime o YAML decifrado, com todos os ambientes. Sem projeto, usa o da pasta atual e depois o `BOTO_PROJECT`. Não tem opções.

## `boto console`

Sinopse: `boto console [projeto]`

Abre um IRB com o código carregado: a solution inteira, ou só o projeto e as refs dele. O ambiente vem de `BOTO_ENV` (padrão `development`). Não tem opções.

## `boto db`

Sinopse: `boto db <migrate|rollback|status> [projeto] [--steps N]`

Aplica, desfaz ou lista as migrations dos projetos com `:database`. Precisa da gem `boto-rb-data`. Sem projeto, faz todos os projetos com `:database`. O ambiente vem de `BOTO_ENV` (padrão `development`).

| Subcomando | O que faz |
|---|---|
| `migrate` | Aplica as migrations pendentes. |
| `rollback` | Desfaz as últimas migrations aplicadas. Exige o projeto. |
| `status` | Lista cada migration com o estado. |

| Flag | Padrão | Descrição |
|---|---|---|
| `--steps N` | `1` | Quantas migrations desfazer. Só vale com `rollback`, e `N` precisa ser positivo. |

## `boto job`

Sinopse: `boto job <list|status|retry|run|prune> [projeto] [args] [opções]`

Mostra os jobs de um projeto com `:jobs`, repete um ou roda um agora. Precisa da gem `boto-rb-jobs`. Sem projeto, usa o da pasta atual ou o `BOTO_PROJECT`. Veja [Jobs]({{ '/guide/jobs/' | relative_url }}).

| Subcomando | O que faz |
|---|---|
| `list` | Lista os jobs mais novos. |
| `status <id>` | Mostra um job e, num lote, os steps dele. |
| `retry <id>` | Devolve à fila um job que falhou. |
| `run <nome> [param=valor ...]` | Roda um job agora, neste processo. |
| `prune` | Apaga lotes concluídos antigos. Exige `--older-than`. |

| Flag | Padrão | Descrição |
|---|---|---|
| `--status STATUS` | todos | `queued`, `running`, `completed`, `failed` ou `discarded` (list). |
| `--job NOME` | todos | Só os jobs de uma classe (list). |
| `--limit N` | `20` | Quantos jobs mostrar (list). |
| `--again` | desligado | Roda um lote que já está concluído (run). |
| `--older-than IDADE` | — | Idade em dias ou horas, como `90d` ou `12h` (prune). |

## `boto run`

Sinopse: `boto run [projeto] [--port N] [--host H] [--shutdown-timeout N] [--drain-delay N] [--processes N|auto] [--io-timeout N] [--no-reload]`

Sobe os serviços da solution, ou só o projeto e as refs dele, num processo. Com um projeto `gateway`, tudo responde na porta dele, em `/<projeto>`, e cada serviço segue na própria porta. Um spa servido ganha o Vite (`npm run dev`) com proxy para as APIs. Com a gem `boto-rb-management-ui` no bundle, o management UI também sobe ao lado da solution, em `BOTO_MANAGEMENT_PORT` (`3900` por padrão), e a telemetria dos serviços vai para ele. Fora de `development`, sem reload. Em `development`, cada projeto `web` sem `BOTO_SECRET_KEY` ganha uma, acrescentada ao `.env.development.local` dele (fora do git), para que as páginas sigam válidas entre reinícios.

| Flag | Padrão | Descrição |
|---|---|---|
| `--port N` | `3000` | Primeira porta; cada serviço ganha a seguinte. `0` pede uma porta livre. Vence a variável `PORT` e o `.env` do projeto. |
| `--host H` | `BOTO_HOST`, ou `127.0.0.1` | Endereço de bind. Fora do loopback em `development`, sem `BOTO_MONITOR_TOKEN`, gera um token por execução, para o ingest do management UI. |
| `--shutdown-timeout N` | `25` | Segundos para esperar as requisições em andamento no shutdown. |
| `--drain-delay N` | `0` | Segundos de atendimento depois de o readiness virar `503`. |
| `--processes N\|auto` | `1` | Processos por fork: `N`, ou `auto` para o número de núcleos, ou a cota de CPU do contêiner quando ela é menor. Com reload em `development`, fica em 1. |
| `--io-timeout N` | `BOTO_IO_TIMEOUT`, ou `30` | Segundos que um cliente pode ficar sem mandar bytes numa conexão (headers, corpo ou um keep-alive ocioso) antes de ser cortado. Número positivo. Um `heartbeat` de SSE igual ou acima dele é recusado no boot. |
| `--no-reload` | reload ligado em `development` | Não recarrega o código quando ele muda. |

## `boto test`

Sinopse: `boto test [projeto] [--affected] [--base REF]`

Roda `ruby -Itest` em cada projeto que tem `test/`. Antes, prepara o banco de teste (ambiente `test`) quando há `:database` e a gem `boto-rb-data`. Sai com `1` se algum projeto falhar.

| Flag | Padrão | Descrição |
|---|---|---|
| `--affected` | desligado | Só os projetos afetados por mudanças desde `--base`. Não combina com um projeto. `BOTO_PROJECT` é ignorado aqui. |
| `--base REF` | `main` | Ref do git para comparar. Só vale com `--affected`. |

## `boto openapi`

Sinopse: `boto openapi <projeto> [-o FILE] [--api V] [--api-version V]`

Imprime (ou grava) o documento OpenAPI de um projeto HTTP. As rotas são lidas em `development`, sem subir os plugins: o comando não precisa do banco nem dos segredos do projeto. O `boto client` e o `boto check` leem o contrato do mesmo jeito.

| Flag | Padrão | Descrição |
|---|---|---|
| `-o FILE`, `--output FILE` | stdout | Grava o documento em `FILE`, relativo à raiz da solution. |
| `--api V` | — | Só a versão `V` (por exemplo `v2`), com os endpoints sem versão. Não combina com `--api-version`. |
| `--api-version V` | `0.1.0` | Valor de `info.version` do documento completo. |

## `boto generate`

Sinopse: `boto generate <tipo> <projeto> <nome> [args] [opções]`, com o atalho `boto g`.

Gera o arquivo e o teste. Os tipos são `schema`, `model`, `endpoint`, `operation`, `repository` e `migration`. Um `model` gera também o repository e a migration, a não ser que você pule. Os campos aceitam `string{n}`, `decimal{p,s}` e `references`, entre aspas por causa do shell. `attachment` (num `model` ou numa `migration`) é um arquivo guardado, `Boto::Attachment`, e `file{image/png,image/jpeg}` (num `schema`) é um upload, `Boto::FormFile` com esses tipos; os dois vão entre aspas por causa das chaves. `local_time` (num `model`, `schema` ou `migration`) é um campo `Boto::LocalTime`, no fuso da aplicação, com uma coluna `time`. `storage` não recebe nome: `boto g storage <projeto> [s3|r2]` escreve o `config/storage.yml` do projeto, as linhas `app.storage` dos ambientes e, com `s3` ou `r2`, a gem de storage no Gemfile (depois rode `boto bundle`). O teste pode ser desligado no Botofile (`generators: { tests: false }`, por projeto, ou `generators tests: false`). Os tipos incluem também `view` e `component`, em projetos `web`. `boto g view <projeto> <feature>/<ação> [get <rota>]` gera a view em `views/`, com o template ao lado dela e o teste. Se o projeto não tem um endpoint com esse nome, gera também o endpoint em `endpoints/`, com o schema e o teste dele. Uma view é uma página, então só aceita rotas `get`; sem rota, ela sai da ação, como no endpoint. `boto g component <projeto> <nome> [--source <endpoint>]` gera um componente em `components/`, com o template em `views/_components/` e o teste; `--source` nomeia um endpoint do projeto do qual o componente monta os dados.

`job` (`boto g job <projeto> <nome> [campo:tipo ...]`) escreve um job em `src/jobs/`, e `step` (`boto g step <projeto> <nome>`) escreve o step de um lote com o reader, o processor e o writer. Veja [Jobs]({{ '/guide/jobs/' | relative_url }}).

`oidc-login` (`boto g oidc-login <projeto> <provedor>`) gera o login de um provedor declarado com `:oidc` no projeto: `Sessions::Start` (`GET /login/:provider`), `Sessions::Callback` (`GET /login/:provider/callback`) e `Sessions::Destroy` (`POST /logout`), no namespace do projeto, cada um com o teste. Recusa um projeto cujo Gemfile não declara `boto-rb-oidc`, que não tem o plugin `:sessions` ou não tem o plugin `:oidc`, e um nome de provedor que não são palavras minúsculas, como `corp`. Exemplo: `boto g oidc-login painel corp`.

| Flag | Padrão | Descrição |
|---|---|---|
| `--skip-tests` | desligado | Não gera o arquivo de teste. |
| `--force` | desligado | Sobrescreve arquivos que já existem. Não mexe em arquivo de outra pasta. |
| `--body NAME` | — | Schema do corpo da requisição (endpoint). |
| `--returns NAME` | — | Schema da resposta. `[NAME]` para lista (endpoint). |
| `--no-body` | desligado | Não deduz o schema do corpo pela ação (endpoint). |
| `--no-returns` | desligado | Não deduz o schema da resposta pela ação (endpoint). |
| `--table NAME` | plural do nome | Tabela do repository. |
| `--skip-repository` | desligado | Não gera o repository (model). |
| `--skip-migration` | desligado | Não gera a migration (model). |
| `--no-id` | desligado | Tabela sem `id`: as referências viram a chave primária (model). |
| `--no-timestamps` | desligado | Tabela sem `created_at` e `updated_at` (model). |
| `--source ENDPOINT` | — | Endpoint do projeto do qual o componente monta, por exemplo `me/show` (componente). |

Quando o endpoint é `index`, `show`, `create`, `update`, `destroy` ou `search` (a última parte do nome), o verbo e a rota saem da ação:

| Ação | Verbo | Rota |
|---|---|---|
| `index` | GET | coleção |
| `show` | GET | `/:id` |
| `create` | POST | coleção |
| `update` | PATCH | `/:id` |
| `destroy` | DELETE | `/:id` |
| `search` | QUERY | `/search` |

Exemplo: `boto g endpoint catalogo products/show`.

## `boto plugin`

Sinopse: `boto plugin new <gem> [--plugin NAME] [--template NAME] [--http] [--folder FOLDER] [--name NAME] [--ui NAME] [--prefix PREFIX]`

Gera uma gem que estende o Boto: um plugin, um template, um kit de UI, ou mais de um. O template vai em `lib/boto/templates/<nome>/template.rb`. Um nome reservado pelo Boto gera um aviso, e a gem pode colidir com o oficial. O kit de UI vai em `lib/boto/ui/<nome>/ui.rb`, com um componente de exemplo, o CSS, uma pasta de hooks e um teste (veja [Kits de UI]({{ '/guide/views/' | relative_url }}#kits-de-ui)). Também grava um `.rubocop.yml` que herda o estilo do Boto, e põe o RuboCop e os plugins no Gemfile da gem.

| Flag | Padrão | Descrição |
|---|---|---|
| `--plugin NAME` | nenhum | Plugin a gerar, usado como `plugin.use :NAME`. |
| `--template NAME` | nenhum | Template a gerar, usado como `boto add NAME`. |
| `--http` | desligado | O template é um projeto HTTP. Só vale com `--template`. |
| `--folder FOLDER` | `apps` | Pasta do template: `apps`, `libs` ou `workers`. Só vale com `--template`. |
| `--name NAME` | derivado do nome da gem | Nome da extensão, no lugar do derivado. |
| `--ui NAME` | nenhum | Kit de UI a gerar, com o nome em snake case: os componentes do kit carregam sob `Boto::UI::<Nome>::Components`. |
| `--prefix PREFIX` | nenhum | Prefixo das tags do kit, em snake case: `--prefix ui` faz o seletor `button` virar a tag `<ui-button>`. Precisa de `--ui`; `boto` é reservado. |

## `boto templates`

Sinopse: `boto templates <list|install GEM>`

| Subcomando | O que faz |
|---|---|
| `list` | Lista os templates, com a gem de origem de cada um. |
| `install <gem>` | Acrescenta `gem "<gem>"` ao fim do Gemfile, sem reescrever o resto. Recusa se a gem já estiver lá. Depois, rode `bundle install`. |

Não tem flags.

## `boto deploy`

Sinopse: `boto deploy [--shutdown-timeout N] [--drain-delay N] [--processes N|auto] [--io-timeout N]`

Sobe em produção o único projeto HTTP ou spa da solution reduzida. Em produção, escuta em `0.0.0.0`, na porta da variável `PORT`, sem reload. Se `BOTO_ENV` não estiver definida, o comando define `production`. Um spa com `dist/` é servido como arquivos estáticos. Com `BOTO_PROJECT=management-ui`, sobe o management UI no lugar: o painel e o monitor, sem projeto próprio, e precisa da gem `boto-rb-management-ui` no bundle. Um projeto `web` precisa de `BOTO_SECRET_KEY` no ambiente, ou de `secret_key` nas credentials dele, fora de `development`: sem nenhuma das duas, o comando recusa subir (veja {{ '/reference/environment/' | relative_url }}).

| Flag | Padrão | Descrição |
|---|---|---|
| `--shutdown-timeout N` | `25` | Segundos para esperar as requisições em andamento no shutdown. |
| `--drain-delay N` | `0` | Segundos de atendimento depois de o readiness virar `503`. |
| `--processes N\|auto` | `BOTO_PROCESSES`, ou `auto` | Processos por fork. `auto` usa um por núcleo, ou a cota de CPU do contêiner quando ela é menor (`cpu.max` no cgroup v2, `cpu.cfs_quota_us` no cgroup v1). A ordem é a opção, depois `BOTO_PROCESSES`, depois o padrão. |
| `--io-timeout N` | `BOTO_IO_TIMEOUT`, ou `30` | Segundos que um cliente pode ficar sem mandar bytes numa conexão antes de ser cortado, como no `boto run`. A ordem é a opção, depois `BOTO_IO_TIMEOUT`, depois o padrão. |

### `boto deploy prepare`

Sinopse: `boto deploy prepare <projeto> --out DIR`

Monta a solution reduzida de um serviço: o fecho das refs, um Botofile só com eles e só as gems desses grupos. Um spa sem refs leva o `src/api/` fresco. O `DIR` precisa estar fora da solution e vazio. Nenhum arquivo `*.key` é copiado: o `config/credentials.yml.enc` vai, o `config/master.key` não. Sem projeto, usa `BOTO_PROJECT`. O management UI é preparado com `boto deploy prepare management-ui --out DIR`: ele não tem pasta de projeto, então o comando não leva projeto nenhum.

| Flag | Padrão | Descrição |
|---|---|---|
| `--out DIR` | obrigatório | Pasta da solution reduzida. Fora da solution e vazia. |

## Ver também

- [Plugins e opções]({{ '/reference/plugins/' | relative_url }})
- [config/app.rb]({{ '/reference/configuration/' | relative_url }})
- [Variáveis de ambiente]({{ '/reference/environment/' | relative_url }})
