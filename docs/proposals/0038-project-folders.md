# 0038: pastas livres no projeto

Status: aprovada

## Problema

As pastas de código de um projeto são fixas (`Boto::Project::CODE_DIRS`:
`endpoints`, `middlewares`, `operations`, `models`, `repositories` e
`schemas`). Só elas são carregadas, e não há como mudar isso:

- **Pasta nova, como `utils/money.rb`:** nunca é carregada. O boot passa,
  `boto check` passa, e o erro só aparece no request que usa a constante, como
  500 `NameError: uninitialized constant Catalogo::Money`. Foi testado.
- **Outra arquitetura, como `domain/models/order.rb`:** também não é carregada.
  Além disso, `boto generate`, `boto db` e o reload continuam olhando as pastas
  padrão.

A ideia é que o dev organize o projeto como achar melhor. O `boto add` continua
criando a estrutura atual, que segue sendo a padrão.

## API pública

### Nada a declarar para pastas novas

Qualquer pasta do projeto com `.rb` é carregada. As pastas padrão são **raiz**,
como hoje. As outras viram **namespace** com o próprio nome, para que a
constante diga de onde veio:

| Arquivo | Constante |
|---|---|
| `models/order.rb` | `Pedidos::Order` (como hoje) |
| `endpoints/users/show.rb` | `Pedidos::Users::Show` (como hoje) |
| `utils/money.rb` | `Pedidos::Utils::Money` |
| `domain/services/pricing.rb` | `Pedidos::Domain::Services::Pricing` |

### `paths:` no Botofile: outra arquitetura

```ruby
# Botofile
project "pedidos", template: :webapi,
        paths: { models: "domain/models", repositories: "infra/repositories",
                 endpoints: "http/endpoints", migrations: "infra/db/migrations" }

# ou no bloco, como o generators
project "pedidos", template: :webapi do
  paths models: "domain/models", ignore: %w[scripts]
end
```

Uma pasta declarada em `paths:` ocupa o lugar da padrão e é raiz:

| Arquivo | Constante |
|---|---|
| `domain/models/order.rb` | `Pedidos::Order` |
| `http/endpoints/users/show.rb` | `Pedidos::Users::Show` |
| `domain/services/pricing.rb` (não declarada) | `Pedidos::Domain::Services::Pricing` |
| `models/legacy.rb` (a padrão, agora sem uso) | `Pedidos::Models::Legacy` |

As ferramentas seguem o `paths:`:

- `boto g model pedidos order` grava `domain/models/order.rb` e
  `test/domain/models/order_test.rb` (o teste espelha o caminho real).
- `boto db migrate pedidos` lê `infra/db/migrations`.
- O reload de `boto run` vigia todas as pastas carregadas.
- `boto check` confere o isolamento em tudo que é carregado.

### Assinaturas

- `project name, template:, refs:, generators:, paths: nil`.
- O bloco do `project` ganha `paths(**options)`. Declarar no keyword e no
  bloco ao mesmo tempo é erro, como o `generators`.
- Chaves de `paths:`:
  - `endpoints`, `middlewares`, `operations`, `models`, `repositories`,
    `schemas` e `migrations`: cada uma aceita uma pasta (String), relativa ao
    projeto;
  - `ignore`: lista de pastas que não são carregadas.
- **Pastas reservadas** (nunca carregadas): `config`, `db`, `test`, `bin`,
  `tmp`, `log`, `vendor`, `public`, `node_modules`, `script` e `scripts`.
  Arquivos `.rb` soltos na raiz do projeto também não são carregados.

## Estrutura

**`boto-rb`**

- `solution/project.rb`:
  - `CODE_DIRS` vira `DEFAULT_PATHS` (tipo para pasta);
  - entram `RESERVED_DIRS` e `Project#paths` (as padrão mescladas com o
    `paths:`);
  - entram `#code_dirs` (as pastas raiz) e `#ignored_dirs`.
- `solution/botofile.rb` e `botofile/settings.rb`: lêem e validam o `paths:`
  (ver Segurança).
- `solution/project_loader.rb`:
  - registra a pasta do projeto como raiz do namespace;
  - ignora as reservadas, as do `ignore` e os `.rb` da raiz;
  - registra cada pasta de `#code_dirs` como raiz aninhada. O Zeitwerk
    suporta isso: a raiz de fora pula a de dentro.
- `solution/isolation.rb`: varre tudo que é carregado, mais `config` e
  `test`, no lugar do `SOURCE_DIRS` fixo.

**`boto-rb-cli`**

- `commands/run.rb`: o glob do reload vem das pastas carregadas de cada
  projeto.
- `support/blueprint.rb`, `repository_blueprint.rb`, `project_folder.rb` e
  `migration_blueprint.rb`: a pasta de cada tipo vem de `project.paths`.
- `support/database_tasks.rb`: `migrations` vem de `project.paths`.

**`boto-rb-data`**: nada muda; o `Migrator` já recebe a pasta.

**Docs**

- README (estrutura do projeto e a seção nova) e CLAUDE.md (estrutura de
  pastas e regra de namespace).

## Fase do roadmap

Fase 2 (organização da solution), antes da Fase 3. Versão 0.28.0, junto com a
0037.

## Performance

- **Boot:** o Zeitwerk percorre a pasta do projeto uma vez, como já faz com
  as pastas padrão; o custo cresce com o número de pastas, não por request.
- **Por request:** nada muda, porque o código já está carregado (eager load em
  produção).
- **Reload em development:** o vigia passa a olhar mais pastas. Usa o mesmo
  `FileWatcher`, por glob.

## Segurança

- **`paths:` fica dentro do projeto:**
  - sem `..`, sem caminho absoluto, sem link simbólico para fora;
  - nunca dentro de outro projeto da solution.

  Sem essas regras, um projeto poderia carregar o código de outro e escapar do
  isolamento. O Botofile recusa com a linha do erro.
- **Duas chaves na mesma pasta** (`models` e `schemas` em `domain`) é erro:
  as constantes colidiriam.
- **Pasta reservada declarada em `paths:`** (ex.: `models: "config"`) é erro.
- Os arquivos de `ignore` e das pastas reservadas continuam sendo copiados
  pelo `deploy prepare`, como hoje. Só não são carregados.

## Compatibilidade

- **Projeto só com as pastas padrão:** não muda nada (mesmas constantes, mesmos
  arquivos gerados).
- **Projeto com uma pasta extra de `.rb`** (ex.: `lib/`, `support/`): passa a
  ser carregado. Um arquivo que não define a constante esperada (um script
  solto) faz o boot falhar com a mensagem do Zeitwerk, que cita o arquivo. A
  correção é pôr a pasta em `ignore` ou numa reservada.
  - Por isso é uma minor com aviso no CHANGELOG.
  - O `boto check` da 0.28 lista as pastas novas carregadas fora das padrão,
    para quem atualiza ver antes do deploy.
- **CHANGELOG:**
  - Added: pastas livres como namespace, `paths:` e `ignore`;
  - Changed: pastas extras passam a ser carregadas, com o que conferir.

## Testes planejados

- **Loader:**
  - pasta padrão é raiz;
  - pasta extra é namespace (`utils/money.rb` vira `Pedidos::Utils::Money`);
  - `paths:` torna a pasta raiz (`domain/models/order.rb` vira
    `Pedidos::Order`), aninhada numa pasta namespace;
  - reservadas, `ignore` e `.rb` da raiz não são carregados;
  - a padrão substituída vira namespace;
  - reload de arquivo numa pasta extra.
- **Botofile:**
  - `paths:` no keyword e no bloco; os dois juntos é erro;
  - chave desconhecida, `..`, caminho absoluto, pasta de outro projeto,
    reservada ou repetida: erro com a linha.
- **Isolamento:** um acesso sem referência numa pasta extra é acusado.
- **CLI:**
  - `boto g` de cada tipo grava na pasta declarada e o teste espelhado;
  - `boto db migrate` lê a pasta declarada;
  - `boto run` recarrega ao mudar um arquivo de pasta extra;
  - `boto check` lista as pastas extras carregadas.
- **E2E:** um projeto com `domain/models`, `infra/repositories` e `utils/`,
  com `boto g model`, `boto db migrate`, `boto run`, `boto check` e
  `boto deploy`.

## Alternativas descartadas

- **Pasta extra como raiz (estilo Rails):** `utils/money.rb` viraria
  `Pedidos::Money`, que parece model; a constante perde a origem.
- **Só avisar sobre pastas não carregadas:** tira o erro silencioso, mas não
  dá liberdade de organização.
- **Acrescentar só `lib/` às pastas padrão:** resolve o `utils`, mas não
  outras arquiteturas.
- **`paths:` no `config/app.rb`:** o CLI (generate, db, check) teria de subir
  o app para saber onde ficam as pastas; o Botofile já é lido sem subir nada.
- **Várias pastas por tipo (`models: %w[domain/models core/models]`):** mais
  regras de colisão e de qual pasta o `boto g` usa; dá para acrescentar
  depois, se for pedido.
- **`paths:` no nível da solution:** cada projeto pode ter uma arquitetura;
  fica para depois, se for pedido.

## Desvios na implementação

- **"Nunca dentro de outro projeto"** não tem checagem própria: sai de graça
  das outras regras. O `paths:` só aceita caminho relativo sem `..`, `.` ou
  segmento vazio, e o loader recusa qualquer pasta carregada (raiz ou extra)
  cujo caminho real saia do projeto (link simbólico).
- **Pastas que começam com ponto** (`.git`, `.cache`) nunca são carregadas.
- **Uma pasta de `migrations` declarada fora de `db/`** fica entre as ignoradas
  do loader: migrations não definem constante.
- **O reload** vigia também a pasta de cada tipo antes de ela existir (uma
  `schemas/` criada com o `boto run` no ar).
