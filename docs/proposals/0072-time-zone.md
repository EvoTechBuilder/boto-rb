# 0072: fuso horário da aplicação

Status: aprovada (2026-12-15). Plano: [2026-12-15-time-zone](../plans/2026-12-15-time-zone.md). A `boto-rb-orm` citada abaixo virou a camada `Boto::Orm` dentro da `boto-rb-data` (emenda de 2026-12-14 da 0071).

## Problema

O Boto trata datas e horas sempre como instantes absolutos: um param `Time`
exige o offset (`Z` ou `-03:00`), a resposta sai com o offset que o `Time`
tem e a `boto-rb-orm` grava e lê tudo em UTC (`Decoder.encode` faz `getutc`,
o SQLite lê texto sem zona como UTC e o PostgreSQL usa o
`TimestampUtc`). Falta:

- **Um fuso da aplicação.** Uma clínica em São Paulo quer receber
  `"2026-12-12T10:00"` como 10h de São Paulo, responder `-03:00` e calcular
  "hoje" no fuso dela. Hoje cada projeto converte à mão, com `getlocal` e
  offsets fixos espalhados pelo código.
- **A escolha do fuso de gravação.** Um banco legado (ou lido por outra
  ferramenta) guarda a hora local; o Boto só sabe gravar UTC.
- **Um campo que já faz a conversão.** O campo `Time` devolve o fuso de
  quem criou o valor (UTC quando veio do banco); nada leva o valor ao fuso da
  aplicação sozinho.

## API pública

### Botofile: o fuso da solution

```ruby
solution "clinica"
time_zone "America/Sao_Paulo"                    # fuso da aplicação; o banco grava em São Paulo

project "agenda", template: :webapi
```

```ruby
time_zone "America/Sao_Paulo", database: "UTC"   # fuso da aplicação em São Paulo; o banco grava em UTC
```

| Botofile                               | Fuso da aplicação | Fuso de gravação |
|----------------------------------------|-------------------|------------------|
| sem `time_zone`                        | UTC               | UTC (como hoje)  |
| `time_zone "America/Sao_Paulo"`        | São Paulo         | São Paulo        |
| `time_zone "America/Sao_Paulo", database: "UTC"` | São Paulo | UTC          |

- O nome é um fuso IANA (`"America/Sao_Paulo"`, `"Europe/Lisbon"`, `"UTC"`).
  Um nome desconhecido para o Botofile com a linha e uma sugestão
  (`"America/Sao_Paul"` -> `"America/Sao_Paulo"`).
- O fuso é da solution, não do projeto: no modo dev a solution roda num
  processo, e uma library referenciada por dois projetos não teria fuso
  definido se cada projeto escolhesse o seu. O `boto deploy prepare` leva a
  linha para o Botofile reduzido.
- Lido no boot e congelado: `Time.zone` (o fuso da aplicação) e
  `Boto.database_time_zone` (o de gravação, lido só pelo `:database`), objetos
  `Boto::TimeZone` só de leitura.

### `Boto::LocalTime`: o campo que segue o fuso da aplicação

Um tipo marcador, como `Boto::Boolean` e `Boto::Uuid`: o valor é um `Time`
do Ruby, sempre no fuso da aplicação.

```ruby
class Agenda::AppointmentSchema < Boto::Schema
  field :starts_at, Boto::LocalTime
end

class Agenda::Appointment < Boto::Model
  field :starts_at, Boto::LocalTime
  field :created_at, Boto::LocalTime
end

class Agenda::Appointments::Create < Boto::Endpoint
  post "/appointments"
  body Agenda::AppointmentSchema
  returns Agenda::AppointmentSchema

  def call(body:)
    body.starts_at          # => 2026-12-12 10:00:00 -0300, de "2026-12-12T10:00" ou "2026-12-12T13:00Z"
    repository(:appointments).create(starts_at: body.starts_at)
  end
end
```

O que o `Boto::LocalTime` faz em cada ponta:

| Onde                    | `Time` (sem mudança)                        | `Boto::LocalTime`                                   |
|-------------------------|---------------------------------------------|-----------------------------------------------------|
| param, `body`, schema   | exige offset; mantém o offset recebido      | offset opcional; sem offset, é hora do fuso da aplicação; converte para ele |
| resposta JSON           | `iso8601(3)` no offset do valor             | `iso8601(3)` no offset do fuso da aplicação         |
| `Boto::Model`           | aceita `Time`, guarda como veio             | aceita `Time`, guarda no fuso da aplicação          |
| leitura do banco        | `Time` no fuso de gravação                  | `Time` no fuso da aplicação                         |
| gravação no banco       | no fuso de gravação                         | no fuso de gravação                                 |
| OpenAPI                 | `format: date-time`                         | `format: date-time` e `x-boto-time-zone: "America/Sao_Paulo"` |

O `Time` continua estrito: quem já usa não vê mudança na entrada. Na
gravação os dois obedecem o fuso de gravação, porque a coluna é a mesma.

Uma hora sem offset que não existe no fuso (o pulo da entrada do horário de
verão) é 422 com `"must be a valid time in America/Sao_Paulo"`; uma hora
repetida (a saída do horário de verão) fica com a primeira ocorrência.

### Para o código do projeto

```ruby
Time.zone.now                       # => Time no fuso da aplicação (aceita clock:)
Time.zone.today                     # => Date de "hoje" no fuso da aplicação
Time.zone.local(2026, 12, 12, 10)   # => 2026-12-12 10:00:00 -0300
Time.zone.at(time)                  # => o mesmo instante no fuso da aplicação
Time.zone.name                      # => "America/Sao_Paulo"
```

`Time.zone` é um método de classe que o `boto-rb` acrescenta ao `Time` do
Ruby (`Boto::CoreExt::TimeZone`, num `Time.singleton_class.prepend` feito uma
vez ao carregar a gem). O `Time#zone` de instância, do próprio Ruby, não
muda. Se outra gem do bundle já definiu `Time.zone`, o boot para com
`Boto::TimeZone::ConflictError`, que diz qual gem o definiu (pelo
`source_location`): as duas não convivem no mesmo processo.

### Geradores

`boto g model agenda appointment "starts_at:local_time"` gera
`field :starts_at, Boto::LocalTime` e a coluna `time` na migration. Com
`time_zone` no Botofile, os `created_at`/`updated_at` gerados passam a ser
`Boto::LocalTime`; sem ele, seguem `Time`.

### Nos testes

```ruby
Boto::TimeZone.use("Europe/Lisbon") do
  # Time.zone vale Lisboa só dentro do bloco, nesta fiber
end
```

## Estrutura

**`boto-rb` (core)**

```
gems/boto-rb/lib/boto/
├── time_zone.rb            # Boto::TimeZone: nome, now/today/local/at, use (testes), lookup com sugestão
├── time_zone/conflict_error.rb
├── local_time.rb           # Boto::LocalTime, marcador como Boto::Uuid
├── core_ext/time_zone.rb   # Time.zone (prepend no singleton do Time) e a checagem de conflito
└── types/
    ├── coercion.rb         # local_time: ISO 8601 com offset opcional, convertido ao fuso
    └── scalar.rb           # entrada Boto::LocalTime em DEFINITIONS (dumper com o offset do fuso)
```

- `Solution::Botofile#time_zone(name, database: nil)` guarda os dois nomes;
  o `Solution::Boot` resolve os `Boto::TimeZone` antes de carregar os
  projetos (os schemas já encontram o fuso ao serem declarados).
- `Boto::Model::Strictness` aceita `Time` num `Boto::LocalTime` e converte.
- O `OpenApi` escreve o `x-boto-time-zone`.

**Dependência nova: `tzinfo`** no gemspec do `boto-rb`. O Ruby não traz a base
de fusos IANA, e as regras de horário de verão mudam por lei; o `tzinfo` é
Ruby puro, lê o `zoneinfo` do sistema e o `Time` do Ruby aceita os objetos
dele como zona (`Time.new(..., in: zone)`, `time.getlocal(zone)`). Em imagem
sem `zoneinfo`, o boot falha pedindo `tzinfo-data` no `Gemfile`. É o ponto
desta proposta que precisa de aprovação explícita (regra de dependência de
runtime).

**`boto-rb-orm`**

- `Boto::Orm.connect(url, size:, time_zone: nil)`: o fuso de gravação do pool
  (qualquer objeto que o `Time` aceita como zona; `nil` é UTC). A gem segue
  sem depender do core.
- `Decoder.encode(value, zone)`: `getutc` quando UTC (o caminho de hoje),
  senão `getlocal(zone)`, sempre o relógio sem offset na coluna.
- `Decoder::Temporal.parse_time(text, zone)`: texto sem zona é hora do fuso
  de gravação; com zona, como hoje.
- `Adapters::Postgres::TypeMaps`: com fuso diferente de UTC, um decoder de
  `timestamp` que lê o relógio no fuso de gravação no lugar do
  `TimestampUtc`, e o encoder correspondente.

**`boto-rb-data`**

- `Plugins::Database` passa `Boto.database_time_zone` ao `Boto::Orm.connect`.
- `Repository::Mapping::TypeConversion` ganha `Boto::LocalTime` (`getlocal`
  no fuso da aplicação; nada quando os dois fusos são iguais) e
  `ColumnTypes` liga `Boto::LocalTime` à coluna `time`.
- `Repository::Writing#stamp` deixa de forçar `getutc`: o encoder do pool
  aplica o fuso de gravação.

**`boto-rb-cli`**

- Token `local_time` no `boto g model`/`schema`/`migration`.
- `boto check` avisa:
  - `time_zone` sem `database:` com fuso que tem horário de verão (a hora
    repetida da saída do horário de verão não se distingue na coluna);
  - campo `Boto::LocalTime` sem `time_zone` no Botofile (funciona em UTC,
    provavelmente não é o que se quer).

## Fase do roadmap

Entra na 3.0, junto da `boto-rb-orm` (0071), de que depende o fuso de
gravação. O fuso da aplicação e o `Boto::LocalTime` sem banco poderiam sair
antes, numa 2.x, se a 3.0 atrasar.

## Performance

- **Boot:** um lookup do fuso por nome (o `tzinfo` lê e guarda o arquivo do
  `zoneinfo` uma vez). Os decoders do pool e os conversores do mapper são
  escolhidos uma vez; com UTC nos dois, são exatamente os de hoje.
- **Por request:**
  - Sem `time_zone`: nenhuma alocação nova; os caminhos de hoje não mudam.
  - Param ou field `Boto::LocalTime`: um `Time` a mais na conversão (o
    `Time.iso8601` e o `getlocal`), igual ao `Time` de hoje mais um.
  - Leitura do banco com fusos diferentes: um `getlocal` por valor
    `Boto::LocalTime`. Com os dois fusos iguais, o mapper não converte.
  - O cálculo do offset (o `tzinfo` procura a transição) é por valor, sem
    alocar além do `Time`. Teste de alocação no `find` com e sem
    `time_zone`, e benchmark do parse de params antes e depois.

## Segurança

- Nome de fuso só no Botofile, nunca vindo do request: o `tzinfo` não lê
  caminho do sistema a partir de entrada do usuário.
- Hora inexistente no fuso é 422, não uma hora deslocada em silêncio.
- **Risco de dado:** trocar o `time_zone` (ou o `database:`) com dados já
  gravados desloca a leitura deles. O Boto não migra os dados; a doc mostra a
  migration de conversão, e o `boto check` não tem como detectar a troca.
- Default seguro: sem a linha, tudo é UTC como hoje.

## Compatibilidade

- Aditiva (minor dentro da 3.0): sem `time_zone`, nada muda. O `Time`
  continua estrito e em UTC no banco.
- Muda para quem liga o `time_zone` sem `database:`: a gravação passa ao fuso
  local, como pedido.
- `Time.zone` passa a existir em todo processo que carrega o `boto-rb`, mesmo
  sem `time_zone` (vale UTC). Uma gem que também defina `Time.zone` deixa de
  poder ser usada junto: o boot recusa com `ConflictError`.
- CHANGELOG (`Unreleased`): `time_zone` no Botofile, `Time.zone`,
  `Boto::TimeZone`, `Boto::LocalTime`, o token `local_time`, os avisos do
  `boto check` e a dependência `tzinfo`.
- Site (en e pt-BR): página de guia "Datas e fusos" e as referências do
  Botofile, dos tipos e do `boto check`.

## Testes planejados

- `Boto::TimeZone`: lookup, sugestão para nome errado, `now`/`today` com
  `clock:`, `local` em hora inexistente e repetida, `use` isolado por fiber.
- `Time.zone`: devolve o fuso da aplicação, `Time#zone` de instância sem
  mudança, `ConflictError` quando outra definição de `Time.zone` já existe.
- Coerção do `Boto::LocalTime`: com `Z`, com offset, sem offset, hora
  inexistente (422); dump com o offset do fuso; o `Time` sem mudança.
- OpenAPI com `x-boto-time-zone`.
- `boto-rb-orm`: encode e decode em SQLite e PostgreSQL com UTC e com
  `America/Sao_Paulo` (ida e volta do mesmo instante, inclusive na data de uma
  antiga troca de horário de verão de São Paulo).
- `boto-rb-data`: `create`/`find` com as três combinações da tabela, os
  `created_at` no fuso de gravação, alocação do `find` sem `time_zone` igual à
  de hoje.
- Botofile: `time_zone` com e sem `database:`, nome inválido com linha;
  `deploy prepare` levando a linha.
- CLI: token `local_time` nos geradores e os dois avisos do `boto check`.
- Exemplo: o `clinic-api` passa a usar `time_zone "America/Sao_Paulo",
  database: "UTC"` e `Boto::LocalTime` nos horários das consultas.

## Alternativas descartadas

- **Fuso por projeto em `config/app.rb`:** uma library referenciada por
  projetos de fusos diferentes ficaria sem fuso, e no modo dev os projetos
  dividem o processo.
- **Fuso por request (do usuário logado):** útil, mas é outra proposta; esta
  dá a base (`Boto::TimeZone.use`) sem expor no endpoint.
- **`Boto::Time` como nome:** dentro de `module Boto`, um `Time` curto
  passaria a achar a constante do Boto (regra de nomes do projeto).
- **Uma classe de valor própria (não um `Time`):** alocaria um objeto a mais
  por valor e quebraria quem compara e soma `Time`.
- **Mudar o `Time` existente para seguir o fuso:** quebraria quem envia e
  espera offsets explícitos; o tipo novo deixa a escolha com o projeto.
- **Coluna `timestamptz` no PostgreSQL:** guarda o instante, não o relógio
  local, e não existe no SQLite; não atende o banco que precisa da hora local.
- **Só offsets fixos, sem `tzinfo`:** sem dependência, mas erra o horário de
  verão de quem ainda o tem.
- **`Boto.time_zone` no lugar de `Time.zone`:** não mexeria numa classe do
  Ruby, mas foi preterido pela leitura mais natural no código do projeto; o
  custo é o conflito com outra gem que defina `Time.zone`, detectado no boot.
- **`ENV["TZ"]`:** estado global do processo, afeta todas as gems e não é
  conferido no boot.
