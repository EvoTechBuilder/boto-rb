---
title: Dates and time zones
parent: Guide
lang: en
permalink: /guide/time-zones/
nav_order: 9.7
---

# Dates and time zones

How a solution works with local time: the time zone of the application, the time zone the database writes in, the `Boto::LocalTime` field and `Time.zone` in the code.

## The problem

By default Boto works with absolute instants. A `Time` param requires the offset (`Z` or `-03:00`), the response carries the offset the value has, and the database stores everything in UTC. That is right for most APIs, but a clinic in São Paulo wants to receive `"2026-12-12T10:00"` as 10:00 in São Paulo, answer with `-03:00`, and compute "today" in its own zone.

## The time zone of the solution

The Botofile declares the time zone of the whole solution. The name is an IANA zone such as `"America/Sao_Paulo"`, `"Europe/Lisbon"` or `"UTC"`:

```ruby
solution "clinica"
time_zone "America/Sao_Paulo"

project "agenda", template: :webapi
```
{: data-file="Botofile" }

The line sets two zones: the **application zone**, used by `Time.zone` and by `Boto::LocalTime`, and the **write zone**, the clock the database stores. The second one follows the first unless you say otherwise:

| Botofile | Application zone | Write zone |
|----------|------------------|------------|
| no `time_zone` | UTC | UTC (as before) |
| `time_zone "America/Sao_Paulo"` | São Paulo | São Paulo |
| `time_zone "America/Sao_Paulo", database: "UTC"` | São Paulo | UTC |

- The zone is one for the whole solution, not per project. In development all projects run in one process, and a library shared by two projects must have a single zone.
- An unknown name is an error at the line, with a suggestion: `"America/Sao_Paul"` gets `did you mean "America/Sao_Paulo"?`.
- Declaring `time_zone` twice is an error.
- `boto deploy prepare` keeps the line in the reduced Botofile.

{: .note }
The time zone is read once at boot and cannot come from a request. Boto never looks up a zone name typed by the user.

## `Boto::LocalTime` and `Time`

`Boto::LocalTime` is a field type, like `Boto::Uuid`. Its value is a `Time` always in the application zone. `Time` keeps working as before and still requires the offset.

```ruby
class Agenda::AppointmentSchema < Boto::Schema
  field :starts_at, Boto::LocalTime
end

class Agenda::Appointment < Boto::Model
  field :starts_at, Boto::LocalTime
  field :created_at, Boto::LocalTime
end
```

| Where | `Time` | `Boto::LocalTime` |
|-------|--------|-------------------|
| param, `body`, schema | requires the offset; keeps the offset received | the offset is optional; without it, the hour is in the application zone; converted to that zone |
| JSON response | `iso8601(3)` with the offset of the value | `iso8601(3)` with the offset of the application zone |
| `Boto::Model` | accepts a `Time`, keeps it as it came | accepts a `Time`, keeps it in the application zone |
| read from the database | `Time` in UTC (the same instant) | `Time` in the application zone |
| write to the database | in the write zone | in the write zone |
| OpenAPI | `format: date-time` | `format: date-time` and `x-boto-time-zone: "America/Sao_Paulo"` |

```ruby
# With time_zone "America/Sao_Paulo" in the Botofile:
# "2026-12-12T10:00"  => 2026-12-12T10:00:00.000-03:00  (no offset: the hour is in São Paulo)
# "2026-12-12T13:00Z" => 2026-12-12T10:00:00.000-03:00  (same instant, shown in São Paulo)
```

{: .note }
The database column is the same for both types, so a `Time` and a `Boto::LocalTime` are written in the write zone. What differs is the value that comes back to the code and to the client.

## `Time.zone` in the code

`Time.zone` is the application zone, a `Boto::TimeZone`:

```ruby
Time.zone.now                       # => Time in the application zone (accepts clock:)
Time.zone.today                     # => Date of "today" in the application zone
Time.zone.local(2026, 12, 12, 10)   # => 2026-12-12 10:00:00 -0300
Time.zone.at(time)                  # => the same instant in the application zone
Time.zone.name                      # => "America/Sao_Paulo"
```

`Time.zone` is a class method that `boto-rb` adds to Ruby's `Time`. The instance method `Time#zone`, from Ruby itself, does not change.

{: .warning }
If another gem in the bundle already defines `Time.zone`, the boot stops with `Boto::TimeZone::ConflictError`, which names the gem that defined it. Both cannot live in the same process.

## Tests

`Boto::TimeZone.use` changes the zone for one block, in the current fiber, so a test can check another zone without changing the others:

```ruby
Boto::TimeZone.use("Europe/Lisbon") do
  # Time.zone is Lisbon only inside this block
end
```

## Daylight saving time

Some local hours do not exist, and some happen twice when the clock changes:

- An hour that does not exist (the jump forward) is refused: a `Boto::LocalTime` param gets a 422 with `"must be a valid time in America/Sao_Paulo"`, and `Time.zone.local` raises `Boto::TimeZone::InvalidTime`.
- An hour that happens twice (the jump back) keeps the first occurrence.

Without `database:`, the database stores the local clock. In a zone with daylight saving time, the repeated hour then cannot be told apart from the first one, so `boto check` warns about `time_zone` without `database:` in such a zone, such as `"Europe/Lisbon"`. Storing in UTC keeps every instant distinct:

```ruby
time_zone "Europe/Lisbon", database: "UTC"
```
{: data-file="Botofile" }

## Time zone data

Boto reads the zone rules with the `tzinfo` gem, which the `boto-rb` brings in. Rules come from the system's `zoneinfo`. In a minimal Docker image without `zoneinfo`, the zone lookup raises `Boto::TimeZone::MissingDataError`, which asks for the `tzinfo-data` gem. Add it to the project's Gemfile and run `boto bundle`:

```ruby
gem "tzinfo-data"
```
{: data-file="apps/agenda/Gemfile" }

## Changing the time zone of data already stored

Changing `time_zone` or `database:` when there is data in the database moves the reading of the old rows: Boto does not migrate the data, and `boto check` cannot detect the change. Before you change the line, convert the stored rows to the new clock with a script of your own, and only then change the Botofile. The conversion depends on the database and on the old zone, so there is no ready-made migration for it.
