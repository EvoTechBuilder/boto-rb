# 0055: credentials criptografadas por projeto (`boto credentials edit`)

## Problema

Hoje os segredos de um projeto vêm só do ambiente e dos `.env*`. Isso tem
dois custos:

- **Fora do git:** os segredos não ficam versionados. Quem entra no projeto
  precisa receber cada variável por fora, e uma variável que falta só aparece
  no boot.
- **Deploy:** cada serviço precisa de uma variável por segredo no
  orquestrador.

O roadmap prevê `boto credentials edit`. A proposta 0050 também já anotou
que a `BOTO_SECRET_KEY` deve poder vir das credentials.

## API pública

### Arquivos (por projeto)

```
apps/pedidos/config/
├── credentials.yml.enc   # criptografado; vai para o git e para a imagem
└── master.key            # a chave; fora do git e da imagem (*.key já está no .gitignore e no .dockerignore)
```

### Conteúdo (o que o editor mostra)

```yaml
# Chaves de topo com o nome de um ambiente valem só nele; as outras valem em todos.
aws:
  access_key_id: AKIA...
  secret_access_key: ...

development:
  stripe:
    api_key: sk_test_...

test:
  stripe:
    api_key: sk_test_fake

production:
  stripe:
    api_key: sk_live_...
  secret_key: 4f0c...   # vira a BOTO_SECRET_KEY do projeto quando o env não tem uma
```

**Regra do ambiente:**

- **Bloco de ambiente:** é uma chave de topo cujo nome é um ambiente. Contam
  como ambientes `development`, `test`, `production`, o `BOTO_ENV` atual e o
  nome de cada pasta em `config/environments/` (como `staging`).
- **Mescla no boot:** as chaves comuns são mescladas em profundidade com o
  bloco do ambiente atual, e o bloco do ambiente vence. Os blocos dos outros
  ambientes somem. Em production, o exemplo acima vira `aws`, `stripe` (a
  chave live) e `secret_key`.

### CLI

```bash
boto credentials edit pedidos     # cria master.key e o arquivo se faltam; abre no $VISUAL/$EDITOR; criptografa ao salvar
boto credentials show pedidos     # imprime o YAML decifrado (todos os ambientes)
boto credentials edit             # dentro de apps/pedidos/, ou com BOTO_PROJECT
```

- **Projeto padrão:** o mesmo dos outros comandos (proposta 0048). Vale o
  explícito, depois o da pasta atual, depois o `BOTO_PROJECT`.
- **Edição:** o YAML decifrado vai para um arquivo temporário com permissão
  0600, fora da solution. Ao fechar o editor:
  - **YAML inválido:** o comando não grava e oferece reabrir o editor.
  - **YAML válido:** grava um `credentials.yml.enc` novo (IV novo).
  - **Nos dois casos,** o temporário é apagado.
- **Primeira vez:**
  - **Chave:** cria a `master.key` (32 bytes aleatórios em hex, permissão
    0600) e um arquivo com um modelo comentado.
  - **Aviso:** diz para guardar a chave num cofre e passá-la ao deploy como
    `BOTO_MASTER_KEY`.

### No código

```ruby
# config/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.use :auth, strategy: :jwt, secret: -> { plugin.credentials.fetch(:jwt, :secret) }
end

# config/app.rb
Boto.configure do |app|
  app.credentials.dig(:feature_flags, :beta)   # nil quando falta
end

# endpoint ou operation
class Pedidos::Payments::Create < Boto::Operation
  def call(order:)
    Stripe::Client.new(api_key: app.credentials.fetch(:stripe, :api_key))
  end
end
```

```yaml
# config/database.yml: o ERB ganha credentials ao lado de env
production:
  url: <%= env.fetch("DATABASE_URL") %>
  password: <%= credentials.fetch(:database, :password) %>
```

**`Boto::Credentials`:** imutável, com chaves Symbol.

- **`fetch(*path)`:** devolve o valor ou levanta `KeyError` com o caminho
  (`credentials: missing pedidos aws.secret_access_key`), nunca com valores.
- **`dig(*path)`:** devolve `nil` quando falta.
- **`[](key)` e `to_h`:** existem; o `to_h` devolve uma cópia profunda.
- **`inspect`:** mostra só as chaves, para um segredo não sair num log ou no
  console.

**De onde vem a chave**, na ordem:

1. `BOTO_MASTER_KEY` do env do projeto (processo e `.env*` do projeto). É o
   caminho do deploy.
2. `config/master.key`.

**`secret_key`:** quando o env do projeto não tem `BOTO_SECRET_KEY`, o
`secret_key` das credentials (já mesclado por ambiente) faz esse papel nos
plugins `:sessions` e `:csrf` e no `boto-rb-web`. Um `BOTO_SECRET_KEY` no env
continua vencendo, para não quebrar quem já usa.

## Estrutura

**`boto-rb` (core):** usa só o OpenSSL, que é da stdlib, então não entra
dependência nova.

- `Boto::Credentials`: o objeto de leitura (`fetch`, `dig`, `[]`, `to_h` e
  `inspect` sem valores).
- `Boto::Credentials::Cipher`: AES-256-GCM, com IV de 12 bytes por gravação
  e tag de 16 bytes. O formato é versionado:
  `boto1:<base64 iv>:<base64 tag>:<base64 dados>`. Um arquivo adulterado ou
  uma chave errada levanta `Boto::Credentials::InvalidKey`, sem detalhe do
  OpenSSL.
- `Boto::Credentials::File`:
  - **Leitura:** lê e decifra, faz `YAML.safe_load` sem aliases e sem
    classes e mescla por ambiente.
  - **Escrita:** criptografa e grava em `credentials.yml.enc.tmp`, depois
    renomeia para o nome final. Uma queda no meio não corrompe o arquivo.
- `Boto::Credentials::KeySource`: acha a chave (env, depois arquivo) e
  confere o formato (64 hex).
- No boot, cada projeto ganha as suas credentials numa decifragem só:
  - `Configuration#credentials`, visível como `app.credentials` e
    `plugin.credentials`;
  - `ProjectContext#credentials`, visível como `app.credentials` no endpoint
    e na operation;
  - `credentials` no ERB do `database.yml`, em `boto-rb-data`.
  - `Boto::Plugin#project_credentials`, para os plugins que leem segredos
    no boot (`:database`, `:sessions`). O nome não é `credentials` porque o
    `:cors` e o `:auth` basic já têm uma opção `credentials:`.
- Uma library roda no contexto do projeto que a usa, então lê as
  credentials dele.
- **Arquivo sem chave:** o boot não falha. As credentials ficam num estado
  que levanta, no primeiro acesso,
  `Boto::Credentials::MissingKey: pedidos: config/credentials.yml.enc needs BOTO_MASTER_KEY or config/master.key`.
  Assim um CI que não usa segredos sobe sem a chave. Quem lê um segredo no
  boot (uma lambda de plugin) falha no boot, com a mesma mensagem.
- **Sem arquivo:** as credentials ficam vazias. O `fetch` levanta
  `KeyError` com a dica `run boto credentials edit pedidos`.

**`boto-rb-security`:** o `SecretKey.secret` passa a aceitar a
`secret_key` das credentials como segunda fonte, depois do env.

**`boto-rb-cli`:**

- `commands/credentials.rb`, com os subcomandos `edit` e `show`.
- `credentials/editor.rb` abre o `$VISUAL`, depois o `$EDITOR`, por
  `Shellwords`. Sem nenhum dos dois, o comando sai com a dica.
- `boto check` ganha dois avisos:
  - `config/master.key` que o git não ignora (`git check-ignore`) ou que já
    está no índice;
  - `credentials.yml.enc` que não decifra com a chave local, quando a chave
    existe.
- `boto deploy prepare` leva o `credentials.yml.enc` e nunca a
  `master.key`, nem quando ela está fora do `.dockerignore`.
- `boto generate`/`boto add` não mudam: o arquivo nasce no primeiro
  `credentials edit`.

**Site (duas línguas):**

- um guia novo `guide/credentials.md`;
- `reference/cli.md` (`boto credentials`);
- `reference/environment.md` (`BOTO_MASTER_KEY`);
- `guide/deploy.md` (passar a `BOTO_MASTER_KEY`);
- `guide/database.md` (`credentials` no ERB).

## Fase do roadmap

Fase 4, antes da 1.0. O item estava como planejado na seção de segurança do
CLAUDE.md.

## Performance

- **Boot:** uma decifragem e um parse de YAML por projeto com o arquivo.
- **Por request:** nada. O `app.credentials` é um objeto pronto, e o `fetch`
  é um `dig` num Hash congelado.

## Segurança

- **Criptografia:** AES-256-GCM do OpenSSL, sem primitiva própria. O IV é
  aleatório a cada gravação, e a tag autentica o arquivo inteiro, então uma
  alteração é detectada.
- **A chave nunca vai para a imagem:**
  - o `*.key` está no `.dockerignore` gerado;
  - o `deploy prepare` exclui a `master.key` de propósito;
  - o `boto check` avisa quando o git não a ignora.
- **Permissões:** `master.key` e o temporário de edição com 0600. O
  temporário vai para fora da solution (`Dir.mktmpdir`) e é apagado mesmo
  quando o editor falha.
- **Nada vaza:** mensagens e `inspect` mostram caminhos de chave, nunca
  valores. Um erro de decifragem não carrega a causa do OpenSSL.
- **YAML:** `safe_load`, sem classes e sem aliases, como o `database.yml`.
- **`show`:** imprime segredos no terminal porque foi pedido.

## Compatibilidade

É uma adição, sem quebra: entra uma minor, com `### Added` no CHANGELOG. A
`BOTO_SECRET_KEY` do env continua vencendo a das credentials.

## Testes planejados

**Core:**

- **Cifra:** ida e volta; IV diferente a cada gravação; chave errada e
  arquivo adulterado levantam `InvalidKey`; formato desconhecido levanta
  erro.
- **Mescla por ambiente:**
  - comuns com o bloco atual, em profundidade, com o ambiente vencendo;
  - os blocos dos outros ambientes somem;
  - uma pasta de `config/environments/` conta como ambiente.
- **Origem da chave:** env antes do arquivo; formato inválido dá erro;
  arquivo sem chave só falha no acesso; sem arquivo, credentials vazias.
- **Leitura:** `fetch` com caminho ausente levanta `KeyError` sem valores;
  `inspect` sem valores.
- **Acesso:** `app.credentials`, `plugin.credentials` e o endpoint chegam ao
  mesmo objeto.

**Gems:**

- **data:** `credentials.fetch` no ERB do `database.yml`.
- **security:** `secret_key` das credentials sem env; o env vence.

**CLI:**

- **`edit`:** com um editor falso (um script que escreve no arquivo), a
  primeira vez cria a chave com 0600 e o arquivo; uma edição grava; YAML
  inválido não grava; o temporário some.
- **`show`:** imprime o YAML.
- **`boto check`:** avisa sobre a chave rastreada pelo git.
- **`deploy prepare`:** leva o `.enc` e não leva a chave.

**Suítes completas,** com YJIT ligado e desligado.

## Alternativas descartadas

- **Credentials na raiz da solution:** cada imagem levaria os segredos de
  todos os projetos. Decisão: por projeto.
- **Um arquivo e uma chave por ambiente** (`credentials/production.yml.enc`):
  são mais arquivos e chaves para guardar. Decisão: blocos por ambiente num
  arquivo só.
- **Acesso por método** (`credentials.aws.secret_access_key`): exigiria
  `method_missing`, e um erro de digitação viraria `nil` em silêncio. O
  `fetch` com caminho falha com o nome da chave.
- **`Boto.credentials` global:** em development a solution roda num processo
  só, com vários projetos. Um global não sabe de qual projeto ler.
- **Falhar no boot quando há arquivo sem chave:** obrigaria todo CI a ter a
  chave, mesmo sem ler segredos.
- **Gem própria (`boto-rb-credentials`):** o `database.yml` e o
  `SecretKey` leem as credentials no boot, e o OpenSSL já está na stdlib.
