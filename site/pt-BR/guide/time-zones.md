---
title: Datas e fusos
parent: Guia
lang: pt-BR
permalink: /guide/time-zones/
nav_order: 9.7
---

# Datas e fusos

Como uma solution trabalha com a hora local: o fuso da aplicação, o fuso em que o banco grava, o campo `Boto::LocalTime` e o `Time.zone` no código.

## O problema

Por padrão o Boto trabalha com instantes absolutos. Um param `Time` exige o offset (`Z` ou `-03:00`), a resposta leva o offset que o valor tem, e o banco guarda tudo em UTC. Isso é o certo para a maioria das APIs, mas uma clínica em São Paulo quer receber `"2026-12-12T10:00"` como 10h de São Paulo, responder com `-03:00` e calcular o "hoje" no fuso dela.

## O fuso da solution

O Botofile declara o fuso da solution inteira. O nome é um fuso IANA, como `"America/Sao_Paulo"`, `"Europe/Lisbon"` ou `"UTC"`:

```ruby
solution "clinica"
time_zone "America/Sao_Paulo"

project "agenda", template: :webapi
```
{: data-file="Botofile" }

A linha define dois fusos: o **fuso da aplicação**, usado pelo `Time.zone` e pelo `Boto::LocalTime`, e o **fuso de gravação**, o relógio que o banco guarda. O segundo segue o primeiro, a não ser que você diga outra coisa:

| Botofile | Fuso da aplicação | Fuso de gravação |
|----------|-------------------|------------------|
| sem `time_zone` | UTC | UTC (como antes) |
| `time_zone "America/Sao_Paulo"` | São Paulo | São Paulo |
| `time_zone "America/Sao_Paulo", database: "UTC"` | São Paulo | UTC |

- O fuso é um só para a solution inteira, não por projeto. No modo dev todos os projetos rodam num processo, e uma library compartilhada por dois projetos precisa de um único fuso.
- Um nome desconhecido é erro na linha, com sugestão: `"America/Sao_Paul"` recebe `did you mean "America/Sao_Paulo"?`.
- Declarar `time_zone` duas vezes é erro.
- `boto deploy prepare` mantém a linha no Botofile reduzido.

{: .note }
O fuso é lido uma vez no boot e não pode vir de um request. O Boto nunca procura um nome de fuso digitado pelo usuário.

## `Boto::LocalTime` e `Time`

`Boto::LocalTime` é um tipo de campo, como o `Boto::Uuid`. O valor é um `Time` sempre no fuso da aplicação. O `Time` continua funcionando como antes e continua exigindo o offset.

```ruby
class Agenda::AppointmentSchema < Boto::Schema
  field :starts_at, Boto::LocalTime
end

class Agenda::Appointment < Boto::Model
  field :starts_at, Boto::LocalTime
  field :created_at, Boto::LocalTime
end
```

| Onde | `Time` | `Boto::LocalTime` |
|------|--------|-------------------|
| param, `body`, schema | exige o offset; mantém o offset recebido | o offset é opcional; sem ele, a hora é do fuso da aplicação; convertido para esse fuso |
| resposta JSON | `iso8601(3)` com o offset do valor | `iso8601(3)` com o offset do fuso da aplicação |
| `Boto::Model` | aceita um `Time`, guarda como veio | aceita um `Time`, guarda no fuso da aplicação |
| leitura do banco | `Time` em UTC (o mesmo instante) | `Time` no fuso da aplicação |
| gravação no banco | no fuso de gravação | no fuso de gravação |
| OpenAPI | `format: date-time` | `format: date-time` e `x-boto-time-zone: "America/Sao_Paulo"` |

```ruby
# Com time_zone "America/Sao_Paulo" no Botofile:
# "2026-12-12T10:00"  => 2026-12-12T10:00:00.000-03:00  (sem offset: a hora é de São Paulo)
# "2026-12-12T13:00Z" => 2026-12-12T10:00:00.000-03:00  (o mesmo instante, mostrado em São Paulo)
```

{: .note }
A coluna do banco é a mesma para os dois tipos, então um `Time` e um `Boto::LocalTime` são gravados no fuso de gravação. O que muda é o valor que volta para o código e para o cliente.

## `Time.zone` no código

`Time.zone` é o fuso da aplicação, um `Boto::TimeZone`:

```ruby
Time.zone.now                       # => Time no fuso da aplicação (aceita clock:)
Time.zone.today                     # => Date de "hoje" no fuso da aplicação
Time.zone.local(2026, 12, 12, 10)   # => 2026-12-12 10:00:00 -0300
Time.zone.at(time)                  # => o mesmo instante no fuso da aplicação
Time.zone.name                      # => "America/Sao_Paulo"
```

`Time.zone` é um método de classe que o `boto-rb` acrescenta ao `Time` do Ruby. O método de instância `Time#zone`, do próprio Ruby, não muda.

{: .warning }
Se outra gem do bundle já definiu `Time.zone`, o boot para com `Boto::TimeZone::ConflictError`, que diz qual gem a definiu. As duas não convivem no mesmo processo.

## Nos testes

`Boto::TimeZone.use` troca o fuso só dentro do bloco, na fiber atual, então um teste confere outro fuso sem mudar os demais:

```ruby
Boto::TimeZone.use("Europe/Lisbon") do
  # Time.zone é Lisboa só dentro deste bloco
end
```

## Horário de verão

Algumas horas locais não existem, e outras acontecem duas vezes quando o relógio muda:

- Uma hora que não existe (o pulo para a frente) é recusada: um param `Boto::LocalTime` recebe 422 com `"must be a valid time in America/Sao_Paulo"`, e o `Time.zone.local` levanta `Boto::TimeZone::InvalidTime`.
- Uma hora que acontece duas vezes (a volta) fica com a primeira ocorrência.

Sem `database:`, o banco guarda o relógio local. Num fuso com horário de verão, a hora repetida então não se distingue da primeira, por isso o `boto check` avisa sobre `time_zone` sem `database:` nesse tipo de fuso, como `"Europe/Lisbon"`. Gravar em UTC mantém cada instante distinto:

```ruby
time_zone "Europe/Lisbon", database: "UTC"
```
{: data-file="Botofile" }

## Dados de fuso

O Boto lê as regras do fuso com a gem `tzinfo`, que o `boto-rb` traz. As regras vêm do `zoneinfo` do sistema. Numa imagem Docker mínima, sem `zoneinfo`, a busca do fuso levanta `Boto::TimeZone::MissingDataError`, que pede a gem `tzinfo-data`. Adicione-a ao Gemfile do projeto e rode `boto bundle`:

```ruby
gem "tzinfo-data"
```
{: data-file="apps/agenda/Gemfile" }

## Trocar o fuso de dados já gravados

Trocar o `time_zone` ou o `database:` quando já há dados no banco desloca a leitura das linhas antigas: o Boto não migra os dados, e o `boto check` não detecta a troca. Antes de mudar a linha, converta as linhas gravadas para o novo relógio com um script seu, e só depois mude o Botofile. A conversão depende do banco e do fuso antigo, então não existe uma migration pronta para ela.
