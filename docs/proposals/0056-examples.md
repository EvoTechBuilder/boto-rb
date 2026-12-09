# 0056: solutions de exemplo (`examples/`)

Status: aprovada

## Problema

Quem chega ao Boto tem o tutorial do site, que mostra trechos de arquivos,
mas não uma solution inteira para clonar, rodar e ler. Também falta mostrar
as combinações que um time de verdade monta (API com documentação, API com
frontend, monitoramento), e falta um teste de ponta a ponta do framework com
a cara de um projeto real: a suíte de cada gem testa peças, e nenhuma
solution completa roda na CI a cada mudança.

## API pública

Não muda nenhuma API. O que muda é o que o usuário encontra no repositório:
quatro aplicações reais, cada uma mostrando uma combinação.

```
examples/
├── README.md     # tabela: exemplo, o que mostra, templates e plugins, como rodar
├── store/        # loja do tutorial: library + webapi + web + gateway
├── taskboard/    # quadro de tarefas de um time: webapi + spa, ao vivo
├── clinic-api/   # API pública de agendamento: webapi + Swagger UI + Scalar + management-ui
└── helpdesk/     # central de suporte: webapi + Swagger UI + spa + management-ui
```

```bash
git clone https://github.com/EvoTechBuilder/boto-rb
cd boto-rb/examples/helpdesk
bin/setup          # bundle e banco
bin/boto run       # sobe a solution (e o management-ui, quando o exemplo tem)
bin/boto test
```

### `store`: a loja do tutorial

A solution que o `site/_tutorial/replay.sh` constrói nos capítulos 1 a 11:
`catalog` (library), `sales` (webapi com banco, auth e schemas),
`storefront` (web, com componentes e sessão) e `gateway`.

- **Fonte única:** o `replay.sh` passa a copiar a solution do fim do
  capítulo 11 para `examples/store/` (sem banco, log, bundle e
  `node_modules`). Mudou o tutorial, o replay atualiza os dois.

### `taskboard`: quadro de tarefas de um time (webapi + spa)

Um time vê as tarefas do sprint mudarem na tela, sem recarregar, quando
alguém move um card.

- `tasks` (webapi): quadros, colunas e cards com banco; mover um card é uma
  operation que publica no canal do quadro (`publish`); `GET
  /boards/:id/events` com `events` (SSE) e `:pubsub`; `query` para a busca
  de cards.
- **Contas de verdade:** cadastro e login com senha
  (`Boto::Security::Password`, scrypt), token JWT de curta duração emitido
  no login (`app.plugin(:auth).issue_token`, `:auth, strategy: :jwt`),
  `rate_limit` no login contra força bruta e `authorize` por quadro: só
  membros veem e movem os cards. O spa guarda o token em memória e manda
  no header, inclusive no stream SSE (o leitor gerado usa `fetch`).
- `board` (spa React): o cliente TypeScript gerado, a busca e o
  `operation.subscribe` que move os cards ao vivo.
- **Mostra:** cliente tipado, SSE com pub/sub, `boto client --check`.

### `clinic-api`: API pública de agendamento (webapi + Swagger UI + Scalar + management-ui)

Uma clínica expõe a parceiros (planos de saúde, apps de agenda) a consulta
de horários e a marcação de consultas. Não tem frontend: o produto é a API e
a documentação dela.

- `scheduling` (webapi): médicos, especialidades, horários livres e
  consultas, com versões (`/v1` obsoleta com `Sunset`, `/v2` atual),
  `rate_limit` por parceiro, `decimal` no valor da consulta e erros JSON.
- **Chaves de parceiro de verdade:** uma subclasse de
  `Boto::Authentication::ApiKey` cujo `authenticate` procura o digest da
  chave na tabela de parceiros (a chave nunca é guardada em claro) e recusa
  chave revogada; o principal é o parceiro. Um endpoint de administração,
  com login JWT de administrador, emite (a chave aparece uma vez só),
  lista e revoga chaves.
- **Documentação:** `:openapi` em produção, `:swagger_ui` em `/docs` e
  `:scalar` em `/scalar`, lado a lado, para comparar.
- **Monitoramento:** `:telemetry` mandando ao management-ui (o companion no
  `boto run`; em produção, o serviço próprio do `deploy prepare
  management-ui`).
- `domain` (library): regras de agenda (conflito de horário, antecedência
  mínima), testadas sem banco.
- **Mostra:** API com versões e documentação, auth por chave, limites,
  telemetria e N+1 no painel.

### `helpdesk`: central de suporte (webapi + Swagger UI + spa + management-ui)

Clientes abrem chamados; atendentes respondem num console web. Times de
integração usam a mesma API pelo Swagger UI.

- `tickets` (webapi): chamados, mensagens e anexos (`Boto::FormFile` com
  `types:` e `max:`), SLA calculado numa operation, auth `:jwt` com login
  (`Boto::Security::Password`, `issue_token`, `rate_limit` no login) e
  `authorize` por papel (cliente ou atendente), `:openapi` com `:swagger_ui` em `/docs`.
- **Refresh token:** o login devolve o JWT de acesso (15 minutos) e um
  refresh token opaco (`Boto::Security::Token.random`, 30 dias), guardado
  no banco só como digest, com a família a que pertence.
  - `POST /auth/refresh` troca o refresh por um par novo e revoga o
    antigo (rotação). Reusar um refresh já trocado revoga a família
    inteira: quem roubou o token e quem o tinha perdem a sessão, e o
    atendente faz login de novo.
  - `POST /auth/logout` revoga a família.
  - O refresh vai num cookie `HttpOnly`, `Secure`, `SameSite=Strict`, com
    `path=/auth`, fora do alcance do JavaScript; o JWT de acesso fica só
    em memória no spa, que renova antes de expirar e depois de um 401.
  - **Depende de uma mudança no core:** hoje só o `Boto::PageEndpoint` (do
    template web) grava cookies (`set_cookie`, proposta 0052); o
    `Boto::Endpoint` não. Uma proposta própria (0057) leva `set_cookie`,
    `delete_cookie` e a leitura de cookies ao `Boto::Endpoint`, com os
    mesmos padrões seguros, e o OpenAPI passa a descrever o cookie. O
    `helpdesk` é o último exemplo do plano, depois dela.
- **Ao vivo (SSE):** a resposta de um atendente aparece na hora para o
  cliente, e a fila do console recebe os chamados novos sem recarregar.
  `GET /tickets/:id/events` só aceita quem participa do chamado
  (`authorize`), `GET /queue/events` só atendentes; os dois retomam do
  `Last-Event-ID` depois de uma queda. Publicar é uma operation
  (`publish`), e os limites ficam no `app.streams` (`max_per_client:`).
- **Pub/sub entre processos:** `:pubsub` em memória em development e
  `Boto::Redis::PubSubStore` (gem `boto-rb-redis`) em produção, com vários
  processos (`config/environments/production/plugins.rb`).
- `console` (spa React): fila de chamados e conversa, pelo cliente gerado,
  com `operation.subscribe` na fila e na conversa aberta.
- **Monitoramento:** `:telemetry` no `tickets` e `:telemetry, browser: {}`
  no `console`, para o painel mostrar Web Vitals, erros de JS e a latência
  das chamadas no navegador ao lado da do serviço.
- **Credentials:** o `database.yml` de produção lê
  `credentials.fetch(:database, :password)` e o `:jwt` lê o segredo de
  `plugin.credentials` (veja Segurança).
- **Mostra:** spa com telemetria do navegador, login JWT, autorização,
  upload, Swagger UI e SSE com autorização por canal, retomada e Redis
  entre processos (o `taskboard` mostra o SSE no caso simples, num
  processo). A aba Streams do management-ui mostra as conexões abertas.

### Acesso de demonstração

Os exemplos ficam no ar para quem quiser experimentar. Todo acesso que pede
login mostra a quem chega como entrar: ninguém precisa clonar o repositório
ou ler o seed para descobrir uma senha.

- **Contas demo fixas e públicas:** cada exemplo tem uma conta por papel
  (membro do quadro; administrador e parceiro da clínica; cliente e
  atendente do suporte), com login e senha (ou chave) fixos, declarados num
  lugar só por projeto (`src/demo/accounts.rb`). Elas existem só com
  `BOTO_DEMO=1`: o `bin/setup` liga a variável no `.env.development.local`,
  e a instância publicada a liga no ambiente. Sem a variável, o seed não as
  cria e o login delas falha.
- **`GET /demo`** (`skip :auth`, 404 sem `BOTO_DEMO`): lista os acessos do
  exemplo (papel, login, senha ou chave, e onde usar: spa, `/docs`,
  `/scalar`, painel). Entra no OpenAPI e no cliente gerado.
- **Onde aparece:**
  - Na tela de login de cada spa (`board`, `console`), um quadro "Acesso de
    demonstração" lido do `GET /demo`, com um botão que preenche o
    formulário.
  - Nas APIs sem frontend, a descrição do OpenAPI (Swagger UI e Scalar) traz
    a chave do parceiro demo e o login do administrador demo.
  - No `README.md` de cada exemplo e no `examples/README.md`, com o painel
    do management-ui (usuário do `BOTO_MANAGEMENT_USERS` da instância
    publicada).
  - No `store`, que segue o tutorial, o README mostra o token do tutorial.
- **Contas demo não se quebram:** a chave do parceiro demo não é revogável
  (422) e as contas demo não trocam a senha, para um visitante não tirar o
  acesso dos outros. O `bin/setup --demo` recria os dados de demonstração.

### Logo do Boto nos frontends

Todo projeto com tela (`storefront`, `board` e `console`) mostra o logo atual
do Boto no cabeçalho e como ícone da aba, nas versões clara e escura
(`site/assets/boto-logo.svg`, `boto-logo-dark.svg` e `boto-mark.png`).

- **Cópia no projeto:** o exemplo precisa rodar fora do repositório, então
  cada projeto leva a sua cópia dos arquivos: `public/` no spa e
  `src/assets/` no web. Nada aponta para `site/`.
- **Tema:** a versão escura entra com `prefers-color-scheme: dark`
  (`<picture>`), como no README.
- **`store`:** o logo entra no layout do `storefront` no capítulo 9 do
  tutorial, e o `replay.sh` o leva ao `store` com o resto, para o exemplo
  seguir igual ao fim do capítulo 11.
- **Troca do logo:** a skill `release` não mexe neles; um logo novo é
  copiado do `site/assets/` para os três projetos (e para o
  `site/_tutorial/`) no mesmo commit.

### Gems: as publicadas, e as do repositório na CI

O `Gemfile` de cada exemplo é igual ao que o `boto new` e o `boto add`
geram, com as versões publicadas (`gem "boto-rb", "~> 2.0.0"`), e o
`Gemfile.lock` vai para o git. Quem clona roda o exemplo como um projeto
seu.

A CI não usa o RubyGems para as gems do Boto. Ela gera as gems do repositório
(`gem build`), instala, e roda `bundle install --local` em cada exemplo. A
versão do lock é a versão do repositório, então o exemplo testa o código da
mudança. A skill `release` troca a versão nos Gemfiles e locks de
`examples/`, como já faz em `site/_tutorial/`.

## Estrutura

- `examples/README.md` e uma pasta por exemplo: solutions comuns, com
  `Botofile`, `bin/`, `Gemfile`, `Gemfile.lock`, `Gemfile.projects` e um
  `README.md` próprio (o que a aplicação faz, o que mostra do Boto, como
  rodar e os requests de exemplo).
- `site/_tutorial/replay.sh`: copia o fim do capítulo 11 para
  `examples/store/`.
- `.github/workflows/examples.yml`: uma matriz com um job por exemplo (veja
  Testes). Dispara com mudança em `gems/**`, `examples/**` ou no próprio
  workflow, e em tag `v*`.
- `.claude/skills/release/SKILL.md`: troca a versão em `examples/`.
- Site: a página inicial e o fim do tutorial apontam para `examples/`; cada
  página do guia que um exemplo ilustra (SSE, spa, OpenAPI, telemetria,
  autenticação, uploads) ganha um link para ele. O README do repositório
  ganha uma linha com o link.

Nenhuma gem muda nesta proposta. Cookies no `Boto::Endpoint`, de que o
refresh token do `helpdesk` depende, entram na proposta 0057. Se um
exemplo esbarrar noutra falha do framework, ela vira uma correção própria,
com teste na gem.

## Fase do roadmap

Depois da 2.0.0 e antes do beta num serviço da Evo.
Vem depois das propostas 0057 (cookies no endpoint, para o refresh token do
`helpdesk`) e 0058 (`Boto::View`, que muda o `storefront` do tutorial e,
portanto, o `store`).

## Performance

Nada muda no framework. Os jobs dos exemplos rodam em paralelo com a CI das
gems e não entram no benchmark.

## Segurança

- **Sem chave no git:** nenhum exemplo leva `master.key` nem
  `credentials.yml.enc`. Um exemplo com uma chave publicada ensinaria a
  versionar a chave. O `helpdesk` lê as credentials só fora de development
  (o segredo do `:jwt` vem de `.env.development.local` em development), e o
  README mostra o `boto credentials edit`.
- **Sem token fixo de configuração:** fora do `store` (que segue o
  tutorial), nenhum exemplo usa `:bearer` com token de configuração.
- **Contas demo são públicas de propósito:** as senhas e a chave demo estão
  no git e na tela porque o exemplo fica no ar para experimentar (veja
  Acesso de demonstração). Elas só existem com `BOTO_DEMO=1`, passam pelo
  mesmo caminho das contas reais (scrypt, digest da chave, `rate_limit` no
  login) e não dão acesso a nada além dos dados de demonstração. Os
  segredos de verdade (`BOTO_SECRET_KEY`, segredo do JWT, `master.key`)
  nunca vão para o git.
- **Segredos de development:** `BOTO_SECRET_KEY` e o segredo do JWT ficam
  no `.env.development.local`, que o `bin/setup` gera e o `.gitignore`
  ignora.
- **Senhas e chaves:** senhas só com `Boto::Security::Password`; chaves de
  parceiro guardadas como digest e comparadas sem vazar tempo
  (`Rack::Utils.secure_compare`).
- **Management-ui:** em development é o companion local; o README mostra que
  em produção ele exige `BOTO_MONITOR_TOKEN` e `BOTO_MANAGEMENT_USERS`.
- **Rede:** o `boto run` escuta em `127.0.0.1`, o padrão.

## Compatibilidade

Nenhuma mudança de API, então não há impacto em semver. O CHANGELOG ganha
uma linha em `Added`: "`examples/` com as solutions `store`, `taskboard`,
`clinic-api` e `helpdesk`, testadas na CI".

## Testes planejados

Cada exemplo tem testes no próprio projeto (`bin/boto test`), como um
projeto real: endpoints chamados direto, operations e, no spa, o build.

O workflow `examples` roda, para cada exemplo:

1. **Gems e bundle:** gera e instala as gems do repositório, depois
   `bundle install --local`.
2. **Comandos:** `bin/boto check`, `bin/boto test` e, nos exemplos com spa,
   `bin/boto client --check`.
3. **Frontend:** nos exemplos com spa, `npm ci` e `npm run build`. O build
   quebra se o contrato da API mudou.
4. **Fumaça:** `bin/boto deploy prepare <serviço> --out DIR`, depois
   `boto deploy` com `PORT` fixa, `curl` em `/health/ready` e um request de
   negócio autenticado: o job cria um usuário (ou parceiro) pelo seed,
   faz o login pela API e usa o token (ou a chave) devolvido. Nos exemplos
   com documentação, `curl` em `/docs` e, no `clinic-api`, `/scalar`; nos com
   management-ui, `deploy prepare management-ui` e um lote de telemetria
   aceito no `/ingest`. No `helpdesk`, o job sobe um Redis (`services:` do
   GitHub Actions), roda o `boto deploy` com `--processes 2` e confere que
   todas as mensagens postadas chegam ao stream aberto, qualquer que seja o
   processo que atendeu cada POST (em memória, parte se perderia). No
   fim, os processos são encerrados.
5. **Tutorial:** confere que `examples/store/` é igual à solution do
   capítulo 11 que o `replay.sh` gerou.

## Alternativas descartadas

- **`Gemfile` com `path: "../../gems/..."`:** testaria o repositório sem
  `gem build`, mas o exemplo deixaria de ser copiável para fora dele.
- **Exemplo com `master.key` de demonstração:** ensinaria a versionar a
  chave.
- **Um exemplo por template ou por plugin:** aplicações de brinquedo, que não
  mostram como as peças se combinam; quatro aplicações reais cobrem library,
  webapi, web, spa, gateway, os plugins de documentação e o management-ui.
- **Repositório separado de exemplos:** sairia da CI das gems e
  desatualizaria a cada mudança de API.
- **Gerar o `store` à mão:** divergiria do tutorial; o `replay.sh` já
  constrói a mesma solution.
