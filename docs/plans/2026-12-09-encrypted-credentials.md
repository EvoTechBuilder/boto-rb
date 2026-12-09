# Plano: credentials criptografadas por projeto

Status: concluído (2026-12-09)

Proposta: [0055](../proposals/0055-encrypted-credentials.md) (aprovada).

## Objetivo

Cada projeto ganha um `config/credentials.yml.enc` (AES-256-GCM) e uma
`config/master.key` (ou a variável `BOTO_MASTER_KEY`). O conteúdo tem blocos
por ambiente e chaves comuns. As credentials ficam acessíveis como
`app.credentials`, `plugin.credentials` e `credentials` no ERB do
`database.yml`, e são editadas com `boto credentials edit|show`.

## Fora de escopo

- Credentials na raiz da solution.
- Um arquivo por ambiente.
- Rotação de chave (`boto credentials rotate`). Pode vir depois: hoje basta
  `show`, criar uma chave nova e colar.

## Tasks

### 1. Core: `Boto::Credentials` (puro)

**Objetivo:** as peças sem boot, cada uma num arquivo próprio em
`gems/boto-rb/lib/boto/credentials/` (Zeitwerk):

- **`Boto::Credentials`:** recebe um Hash, congela tudo em profundidade e
  converte as chaves para Symbol.
  - `fetch(*path)` levanta `KeyError` com `credentials: missing
    <projeto> a.b`, sem valores.
  - `dig(*path)` devolve `nil` quando falta.
  - `[]` e `to_h` (cópia profunda).
  - `inspect` mostra só as chaves.
  - `Boto::Credentials.empty(project:)` é a forma sem arquivo: o `fetch`
    levanta `KeyError` com a dica `run boto credentials edit <projeto>`.
  - `Boto::Credentials.missing_key(project:, message:)` é a forma com
    arquivo e sem chave: todo acesso levanta `MissingKey`.
- **`Credentials::Cipher`:** AES-256-GCM, IV de 12 bytes, tag de 16 bytes.
  - `encrypt(plaintext, key)` devolve
    `"boto1:<b64 iv>:<b64 tag>:<b64 dados>"`.
  - `decrypt(text, key)` levanta `InvalidKey` (sem a causa do OpenSSL) para
    chave errada, adulteração ou formato desconhecido.
  - A chave chega em hex (64 caracteres) e é convertida em 32 bytes.
- **`Credentials::KeySource`:**
  - `key(env:, path:)` lê `BOTO_MASTER_KEY` do env, depois o arquivo
    (sem espaços nem quebra de linha). Devolve `nil` sem nenhum dos dois.
  - `generate` usa `SecureRandom.hex(32)`.
  - Uma chave sem 64 hex dá `InvalidKey`.
- **`Credentials::Store`** (não use o nome `File`, que é do Ruby):
  - `read(enc_path:, key:)` devolve o Hash do YAML (`safe_load`, sem
    aliases e sem classes).
  - `write(enc_path:, key:, yaml_text:)` confere que o YAML é um Hash,
    criptografa e grava em `<enc>.tmp`, depois renomeia.
  - `Store.load(project:, dir:, env:, env_name:, environment_names:)` é o
    caminho do boot: monta o `Boto::Credentials` já mesclado.
    - Sem arquivo, devolve `empty`.
    - Com arquivo e sem chave, devolve `missing_key` com a mensagem
      `<projeto>: config/credentials.yml.enc needs BOTO_MASTER_KEY or config/master.key`.
    - Com os dois, decifra.
- **`Credentials::Environments.merge(hash, env_name:, names:)`:**
  - os blocos são as chaves de topo em `names`;
  - mescla em profundidade as comuns com o bloco do `env_name`, com o
    bloco vencendo;
  - os outros blocos somem.
- **Erros:** `Boto::Credentials::InvalidKey` e `MissingKey`, subclasses de
  `Boto::App::BootError`.

**Arquivos:**
- `gems/boto-rb/lib/boto/credentials.rb`
- `gems/boto-rb/lib/boto/credentials/{cipher,key_source,store,environments,invalid_key,missing_key}.rb`
- `gems/boto-rb/test/boto/credentials/*_test.rb`

**Testes:**
- Cifra: ida e volta; IV diferente a cada gravação; chave errada,
  adulteração e formato desconhecido.
- Mescla: em profundidade, com o ambiente vencendo; outros blocos somem.
- Origem da chave: env antes do arquivo; formato inválido.
- Store: escrita atômica e YAML que não é Hash.
- `fetch`/`dig`/`inspect` sem valores; `empty` e `missing_key`.

**Dependências:** nenhuma.

**Comando:** `cd gems/boto-rb && bundle exec rake test`.

### 2. Core: ligar as credentials ao boot

**Objetivo:**
- O `Boot` carrega as credentials de cada projeto com `Credentials::Store.load`
  antes de avaliar os config files. Os nomes de ambiente são
  `development`, `test`, `production`, o `env_name` e as pastas de
  `<projeto>/config/environments/`.
- `Configuration` ganha `credentials`, e o `Boto::Plugin::Declarations`
  ganha `plugin.credentials`, para o `config/app.rb` e o
  `config/plugins.rb`.
- `Boto::Plugin#initialize` aceita `project_credentials:` (padrão:
  credentials vazias) e expõe `project_credentials`. O nome não é
  `credentials:` porque o `:cors` e o `:auth` basic já têm uma opção
  `credentials:`. A `Configuration` passa as credentials ao
  montar cada plugin (`configuration.rb`, em volta da linha 235).
- `ProjectContext` ganha `credentials`, para o `app.credentials` no
  endpoint e na operation.

**Arquivos:**
- `gems/boto-rb/lib/boto/solution/boot.rb`
- `gems/boto-rb/lib/boto/configuration.rb`
- `gems/boto-rb/lib/boto/plugin.rb`
- `gems/boto-rb/lib/boto/plugin/declarations.rb`
- `gems/boto-rb/lib/boto/solution/project_context.rb`
- Testes em `gems/boto-rb/test/boto/solution/` e `test/boto/configuration/`

**Testes:**
- Um projeto com `credentials.yml.enc` e `master.key` sobe, e
  `config.credentials`, `plugin.credentials` (numa lambda do
  `plugins.rb`), o plugin montado e o `ProjectContext` leem o mesmo valor
  do ambiente.
- Uma pasta `config/environments/staging/` faz `staging` contar como bloco.
- Arquivo sem chave: o boot sobe, e o `fetch` levanta `MissingKey`.
- `BOTO_MASTER_KEY` no `.env` do projeto vence o arquivo.

**Dependências:** 1.

**Comando:** `cd gems/boto-rb && bundle exec rake test`.

### 3. Data: `credentials` no ERB do `database.yml`

**Objetivo:**
- `ConfigFile.parse`/`load` aceitam `credentials:` (padrão: vazias) e o
  expõem no ERB, ao lado de `env`.
- O plugin `:database` passa o seu `credentials`.
- Os outros chamadores de `ConfigFile` (`grep -rn "ConfigFile\." gems`)
  passam as credentials quando estiverem disponíveis; o `boto db` monta-as
  com `Credentials::Store.load`.

**Arquivos:**
- `gems/boto-rb-data/lib/boto/database/config_file.rb`
- `gems/boto-rb-data/lib/boto/plugins/database.rb`
- Os chamadores no CLI, se houver
- `gems/boto-rb-data/test/boto/database/config_file_test.rb`

**Testes:**
- `<%= credentials.fetch(:database, :password) %>` chega ao `password`.
- Um caminho ausente dá erro sem valor.

**Dependências:** 2.

**Comando:** `cd gems/boto-rb-data && bundle exec rake test`.

### 4. Security e web: `secret_key` das credentials

**Objetivo:**
- `SecretKey.secret(env:, environment:, credentials: nil)` lê, na ordem,
  `BOTO_SECRET_KEY` do env, depois `credentials.dig(:secret_key)`, depois
  as regras de hoje.
- O `:sessions` passa o seu `credentials`.
- O `boto-rb-web` (`web/snapshot.rb` e quem o monta) passa as credentials
  do projeto; descubra o caminho a partir do `AppExtension`.

**Arquivos:**
- `gems/boto-rb-security/lib/boto/security/secret_key.rb`
- `gems/boto-rb-security/lib/boto/plugins/sessions.rb`
- `gems/boto-rb-web/lib/boto/web/snapshot.rb` e quem o monta
- Testes em `gems/boto-rb-security/test` e `gems/boto-rb-web/test`

**Testes:**
- O `secret_key` das credentials vale quando o env não tem a variável.
- O env vence as credentials.
- Fora de development, sem nenhum dos dois, o boot falha como hoje.

**Dependências:** 2.

**Comando:** `cd gems/boto-rb-security && bundle exec rake test`, e
`cd gems/boto-rb-web && bundle exec rake test`.

### 5. CLI: `boto credentials edit|show`

**Objetivo:**
- `commands/credentials.rb` resolve o projeto como os outros comandos
  (explícito, pasta atual, `BOTO_PROJECT`).
- **`edit`:**
  - sem chave, gera `config/master.key` com 0600 e avisa para guardá-la e
    usar `BOTO_MASTER_KEY` no deploy;
  - sem arquivo, começa de um modelo comentado;
  - escreve o YAML num temporário 0600 em `Dir.mktmpdir` e abre o
    `$VISUAL`, depois o `$EDITOR`, por `Shellwords`;
  - YAML inválido não grava e avisa;
  - grava com `Store.write`;
  - apaga o temporário com `ensure`.
- **`show`:** imprime o YAML decifrado.
- **Sem editor:** sai com 1 e a dica `EDITOR="code --wait"`.
- **Registro:** o comando entra no CLI (`grep -rn "Commands::" gems/boto-rb-cli/lib/boto/cli/runner.rb`)
  e na ajuda.

**Arquivos:**
- `gems/boto-rb-cli/lib/boto/cli/commands/credentials.rb`
- `gems/boto-rb-cli/lib/boto/cli/credentials/editor.rb`
- Os testes correspondentes em `gems/boto-rb-cli/test/boto/cli/`

**Testes**, com `EDITOR` apontando para um script falso:
- A primeira vez cria a chave com 0600 e o arquivo.
- Uma edição grava, e o `show` a imprime.
- YAML inválido não grava.
- O temporário some.
- Sem editor, o comando sai com 1.

**Dependências:** 1.

**Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 6. CLI: `boto check` e `deploy prepare`

**Objetivo:**
- **`boto check`** (`warnings/credentials_key.rb`) avisa sobre:
  - `config/master.key` que o git não ignora (`git check-ignore -q`) ou que
    está no índice (`git ls-files --error-unmatch`). Fora de um repositório
    git, não avisa.
  - `credentials.yml.enc` que não decifra com a chave local, quando ela
    existe.
- **`boto deploy prepare`:** nunca copia `config/master.key`, e leva o
  `credentials.yml.enc`.

**Arquivos:**
- `gems/boto-rb-cli/lib/boto/cli/warnings/credentials_key.rb`
- `gems/boto-rb-cli/lib/boto/cli/commands/check.rb`
- O copiador do `deploy prepare` (`gems/boto-rb-cli/lib/boto/cli/deployment/`)
- Os testes correspondentes

**Testes:**
- Os dois avisos, e nenhum aviso com a chave ignorada.
- O `deploy prepare` sem a chave e com o `.enc`.

**Dependências:** 1.

**Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 7. Site, CHANGELOG e contexto (sem subagente)

**Objetivo:**
- **Site, nas duas línguas:**
  - `guide/credentials.md` (novo);
  - `reference/cli.md` (`boto credentials`);
  - `reference/environment.md` (`BOTO_MASTER_KEY`);
  - `guide/deploy.md`;
  - `guide/database.md`.
- **CHANGELOG:** `### Added`.
- **Contexto:** a skill `sync-claude-context`.

**Dependências:** 1 a 6.

**Comando:** a suíte completa com e sem YJIT, e a prova do site.
