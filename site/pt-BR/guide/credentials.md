---
title: Credentials
parent: Guia
lang: pt-BR
permalink: /guide/credentials/
nav_order: 22
---

# Credentials

Cada projeto pode guardar os segredos criptografados em `config/credentials.yml.enc`, que vai para o git e para a imagem. A chave fica em `config/master.key`, fora dos dois: o `.gitignore` e o `.dockerignore` da solution já ignoram `*.key`. A criptografia é AES-256-GCM, do OpenSSL.

## Edição

```bash
EDITOR="code --wait" boto credentials edit pedidos
```

Na primeira vez, o comando cria a chave e um modelo comentado:

```
Created pedidos/config/master.key. Keep it out of git (it is in .gitignore) and give it to deploys as BOTO_MASTER_KEY.
Saved pedidos/config/credentials.yml.enc
```

- **Editor:** o `$VISUAL` e depois o `$EDITOR`. O texto decifrado vai para um arquivo temporário com permissão `0600`, fora da solution, apagado quando o comando termina.
- **YAML inválido:** nada é gravado; num terminal, o comando oferece reabrir o editor sobre o mesmo texto.
- **Leitura:** `boto credentials show pedidos` imprime o YAML decifrado.
- **Projeto:** sem nome, o da pasta atual e depois o `BOTO_PROJECT`.

## Ambientes

Chaves de topo com o nome de um ambiente valem só nele; as outras valem em todos. Os ambientes são `development`, `test`, `production`, o `BOTO_ENV` atual e cada pasta de `config/environments/` (como `staging`).

```yaml
aws:
  access_key_id: AKIA123
production:
  secret_key: abc
```

No boot, as chaves comuns são mescladas em profundidade com o bloco do ambiente atual, que vence, e os outros blocos somem. Com o arquivo acima, `development` vê só `aws`; `production` vê `aws` e `secret_key`.

## No código

```ruby
# config/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.use :auth, strategy: :jwt, algorithms: %w[HS256], secret: -> { plugin.credentials.fetch(:jwt, :secret) }
end

# config/app.rb
Boto.configure do |app|
  app.credentials.dig(:feature_flags, :beta)   # nil when missing
end

# endpoint or operation
app.credentials.fetch(:aws, :access_key_id)
```

- **`fetch(*path)`** devolve o valor ou levanta `KeyError` com o caminho (`credentials: missing pedidos aws.secret_access_key`), nunca com valores.
- **`dig(*path)`** devolve `nil` quando falta.
- **`inspect`** mostra só as chaves: `#<Boto::Credentials pedidos keys=[:aws, :secret_key]>`.
- **Plugins** leem as credentials do projeto em `project_credentials`.
- **`database.yml`:** o ERB tem `credentials` ao lado de `env`, e uma chave que falta no bloco de outro ambiente não quebra o boot (veja [Banco de dados]({{ '/guide/database/' | relative_url }})).

```yaml
production:
  url: <%= env.fetch("DATABASE_URL") %>
  password: <%= credentials.fetch(:database, :password) %>
```
{: data-file="apps/pedidos/config/database.yml" }

## `secret_key`

Sem `BOTO_SECRET_KEY` no ambiente do projeto, o `secret_key` das credentials (já mesclado por ambiente) faz o papel dela no `:sessions`, no `:csrf` e nas views do template `web`. A `BOTO_SECRET_KEY` do ambiente continua vencendo.

## A chave

A chave vem, nessa ordem, da `BOTO_MASTER_KEY` do ambiente do projeto (o processo e os `.env*` dele) e do `config/master.key`. Um deploy não tem `master.key`: passe a chave ao container como `BOTO_MASTER_KEY`.

Um projeto com o arquivo mas sem a chave sobe; a primeira leitura de uma credential levanta `Boto::Credentials::MissingKey`. Chave errada ou arquivo alterado param o boot.

{: .warning }
Perdeu a chave, perdeu as credentials: guarde o `master.key` num gerenciador de senhas ou num cofre.

O `boto check` avisa sobre um `config/master.key` que o git não ignora ou que está no índice, e sobre credentials que não abrem com a chave local. O `boto deploy prepare` nunca copia arquivos `*.key`.
