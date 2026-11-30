# 0032: `boto new --dev-container`

Status: **implementada**

## Problema

Para trabalhar numa solution, o dev precisa ter na máquina o Ruby da
`.ruby-version`, as ferramentas de build das gems nativas e o banco do
Botofile (Postgres ou MySQL). Nada disso vem pronto: cada pessoa monta o
ambiente à mão, e as versões variam de máquina para máquina. Um dev container
resolve isso, e editores como VS Code, Zed, RubyMine e o GitHub Codespaces já
sabem abri-lo.

## API pública

```bash
boto new loja --dev-container
boto new loja --dev-container --database postgres
```

Arquivos a mais na solution:

```
loja/
└── .devcontainer/
    ├── devcontainer.json
    ├── Dockerfile
    └── compose.yaml      # só com postgres ou mysql
```

**`Dockerfile`**: a mesma imagem base do Dockerfile do webapi, na versão do
Ruby que gerou a solution, mais o cliente do banco quando houver um:

```dockerfile
ARG RUBY_VERSION=4.0.0
FROM ruby:${RUBY_VERSION}
# postgres: postgresql-client | mysql: default-mysql-client
RUN useradd --create-home --uid 1000 boto && chown -R boto:boto /usr/local/bundle
USER boto
```

**`devcontainer.json`** (sqlite, sem compose):

```jsonc
{
  "name": "loja",
  "build": { "dockerfile": "Dockerfile" },
  "remoteUser": "boto",
  "postCreateCommand": "bin/setup",
  "customizations": { "vscode": { "extensions": ["Shopify.ruby-lsp"] } }
}
```

**Com postgres ou mysql**, o `devcontainer.json` aponta para o
`compose.yaml` (`dockerComposeFile`, `service: app`), que sobe o banco junto:

- o serviço `app` usa `network_mode: service:db`, então o `localhost` das
  URLs padrão do `config/database.yml` já chega ao banco, sem mudar nenhum
  arquivo do projeto;
- postgres: imagem `postgres:17`, `POSTGRES_HOST_AUTH_METHOD=trust` (só para
  development) e `PGUSER=postgres` no `app`;
- mysql: imagem `mysql:8.4`, `MYSQL_ALLOW_EMPTY_PASSWORD=yes`, e um volume
  compartilha `/run/mysqld`, porque o driver usa o socket quando o host é
  `localhost`;
- os dados do banco ficam num volume nomeado, que sobrevive a um rebuild.

Assinatura: `--dev-container` não recebe argumento; sem ele, nada muda no
`boto new`.

## Estrutura

`boto-rb-cli`:

- `templates/dev_container/`: `devcontainer.json.erb`, `Dockerfile.erb` e
  `compose.yaml.erb`. Locals: `name`, `ruby_version` e `database`.
- `commands/new.rb`: a opção `--dev-container`. Gera o template na pasta
  `.devcontainer/` da solution e descarta o `compose.yaml` no sqlite (ou o
  template tem uma pasta por caso, como `templates/database/`; o plano decide
  pelo que der menos código).
- A saída do `boto new` lista os arquivos novos como os demais
  (`create loja/.devcontainer/...`).

## Fase do roadmap

Fase 2 (ferramentas de desenvolvimento, junto com `bin/` e `boto console`).

## Performance

Nenhum efeito no boot nem por request: só arquivos gerados uma vez.

## Segurança

- O banco do dev container aceita conexão sem senha (`trust` e senha vazia).
  Ele só é acessível pela rede do próprio compose, porque a porta não é
  publicada no host. Um comentário no `compose.yaml` diz que a configuração é
  só para development.
- O container roda com o usuário `boto`, não `root`.
- As imagens usam tags de versão (`postgres:17`, `mysql:8.4`), nunca
  `latest`.

## Compatibilidade

- Minor: opção nova, sem mudança para quem não a usa.
- CHANGELOG, em Added: `boto new --dev-container`.

## Testes planejados

- Sem a opção, nenhum arquivo em `.devcontainer/`.
- sqlite: `devcontainer.json` (JSON válido, `build`, `postCreateCommand`
  `bin/setup`, `remoteUser`) e `Dockerfile` com a versão do Ruby, sem
  `compose.yaml`.
- postgres e mysql: `compose.yaml` (YAML válido) com o serviço do banco, a
  imagem certa, o volume e o `network_mode`; `devcontainer.json` com
  `dockerComposeFile`; `Dockerfile` com o cliente do banco.
- `boto help new` cita a opção.
- E2E manual: `devcontainer up` (CLI oficial) com sqlite e postgres, depois
  `bin/setup` e `boto run` dentro do container.

## Fora de escopo

- Gerar o dev container numa solution que já existe (um `boto devcontainer`
  pode vir depois).
- Redis no compose: entra quando houver como saber que a solution o usa.
- Criar os bancos de cada projeto: o `boto db migrate` não cria o banco
  hoje, então com postgres ou mysql o dev precisa rodar `createdb` (ou o
  equivalente) antes. Um `boto db create` resolve isso para todo mundo, com ou
  sem dev container, e merece proposta própria.

## Alternativas descartadas

- **Feature `common-utils` para criar o usuário** (revisto na implementação):
  a imagem `ruby` instala as gems em `/usr/local/bundle`, do `root`, e o
  `bin/setup` como `boto` não conseguiria instalar. O próprio `Dockerfile`
  cria o usuário e passa a pasta para ele, como o Dockerfile do webapi.

- **Imagem `mcr.microsoft.com/devcontainers/ruby`:** as tags andam atrás das
  versões do Ruby, e o Boto já usa a imagem oficial `ruby` no Dockerfile do
  webapi.
- **Expor a porta do banco e mudar as URLs para `db`:** obrigaria mudar o
  `config/database.yml` ou o `.env` de cada projeto; com o `network_mode`
  compartilhado, o `localhost` padrão funciona.
- **Ligar o dev container sempre:** nem todo time usa container; a opção
  mantém a solution enxuta para quem não usa.
