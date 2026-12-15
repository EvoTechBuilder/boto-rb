# 0074: RuboCop no repositório do Boto e nas solutions do `boto new`

Status: implementada

## Problema

Nem o repositório do Boto nem as solutions que o `boto new` cria têm um
linter. O estilo (aspas duplas, `# frozen_string_literal: true`, linhas de
até 120 colunas) depende de revisão manual e já escapou: 400 linhas das
gems passam de 120 colunas. Numa solution, cada time escolhe (ou não) a sua
configuração, e o código que os geradores do Boto escrevem não tem garantia
de passar nela.

## API pública

### Numa solution nova

```
$ boto new loja
...
create  .rubocop.yml
```

```yaml
# loja/.rubocop.yml (do usuário depois de gerado)
inherit_gem:
  boto-rb-cli: config/rubocop.yml   # o estilo e as exclusões do Boto, que mudam com a versão

# Suas regras aqui.
```

```ruby
# loja/Gemfile (o da raiz, que é do usuário)
group :development, :test do
  gem "rubocop", "~> 1.X", require: false
  gem "rubocop-minitest", require: false
  gem "rubocop-performance", require: false
end
```

```
$ bundle exec rubocop          # a solution inteira, da raiz
$ bundle exec rubocop apps/pedidos
```

O `config/rubocop.yml` da `boto-rb-cli` traz:

- os plugins `rubocop-minitest` e `rubocop-performance`;
- `Style/StringLiterals: double_quotes`, `Layout/LineLength: 120`,
  `Style/FrozenStringLiteralComment: always`, `NewCops: enable`;
- `Style/Documentation` e o grupo `Metrics` desligados (a regra de tamanho
  é de julgamento, não um limite que o CI barra);
- as exclusões do layout de uma solution: `Gemfile.projects`, `tmp/`,
  `storage/`, `node_modules/`, `vendor/`, o `src/api/` gerado dos spas e o
  `dist/`.

`TargetRubyVersion` fica de fora: o RuboCop lê o `.ruby-version` da raiz.

O código que os geradores escrevem (`boto new`, `boto add`, `boto g`, `boto
plugin new`) passa sem nenhuma ofensa nessa configuração.

### No repositório do Boto

```yaml
# .rubocop.yml
inherit_from:
  - gems/boto-rb-cli/config/rubocop.yml   # o mesmo estilo das solutions
  - .rubocop_todo.yml
AllCops:
  TargetRubyVersion: 3.4                  # o mínimo do gemspec, não o .ruby-version
  Exclude: [site/**/*, spikes/**/*, examples/**/*]   # os exemplos têm o próprio .rubocop.yml
```

- `bundle exec rake rubocop` na raiz, e um job `lint` no `ci.yml`.
- Cada exemplo de `examples/` ganha o `.rubocop.yml` gerado e passa sem
  ofensas; o `examples.yml` roda `bundle exec rubocop` em cada um.

## Estrutura

- `gems/boto-rb-cli/config/rubocop.yml` (novo; entra no `spec.files`). A
  gem não depende do `rubocop`: o arquivo é só YAML que o RuboCop do
  usuário lê.
- `gems/boto-rb-cli/templates/solution/.rubocop.yml` e as três gems no
  `Gemfile.erb` da solution.
- O template do `boto plugin new` ganha o mesmo `.rubocop.yml` e as gems no
  Gemfile da gem gerada.
- Na raiz do repositório: `.rubocop.yml`, `.rubocop_todo.yml`, as gems no
  `Gemfile`, a task `rubocop` no `Rakefile` e o job `lint` no `ci.yml`.

## Fase do roadmap

2.x, antes da 3.0: não muda API de runtime e entra numa minor da 2.x.

## Performance

Nenhum efeito no boot nem por request: o RuboCop só roda no desenvolvimento
e na CI. O `rubocop-performance` aponta alocações evitáveis no código do
Boto.

## Segurança

O `config/rubocop.yml` só tem regras de estilo e exclusões. Os cops de
`Security` (`Eval`, `Open`, `MarshalLoad`, `JSONLoad`, `YAMLLoad`) seguem
ligados, como no padrão do RuboCop.

## Compatibilidade

Minor. Solutions antigas não mudam: o `boto new` só escreve o arquivo numa
solution nova, e o `.rubocop.yml` de quem já tem o RuboCop não é tocado.
Para uma solution antiga, o guia mostra as linhas a copiar. CHANGELOG:
`.rubocop.yml` no `boto new` e no `boto plugin new`, e o
`config/rubocop.yml` da `boto-rb-cli`.

## Plano de adoção no repositório

1. A configuração entra com o `.rubocop_todo.yml` gerado
   (`--auto-gen-config`): a CI já barra ofensa nova desde o primeiro
   commit.
2. Correções automáticas seguras (`rubocop -a`), um commit por gem, com a
   suíte da gem passando com e sem YJIT.
3. O que sobra no todo sai aos poucos, nas tasks que mexem nos arquivos.
   Mudança só de estilo em caminho quente passa pela skill `benchmark`.

## Testes planejados

- **CLI:** um teste gera uma solution com um projeto de cada template e
  todos os geradores (`model`, `endpoint`, `view`, `component`, `storage`...)
  e roda `rubocop` nela (pulado quando o RuboCop não está no bundle):
  zero ofensas.
- **CLI:** o `boto new` escreve o `.rubocop.yml` e as gems no `Gemfile`; o
  `boto plugin new` também.
- **Gem:** o `config/rubocop.yml` está no `spec.files` e o RuboCop o carrega
  sem erro de configuração.
- **CI:** o job `lint` falha com uma ofensa nova.

## Fora de escopo

- `boto lint` ou o RuboCop dentro do `boto check`: o `bundle exec rubocop`
  já é o comando que todo dev Ruby conhece.
- Formatação automática no `boto g` (o código gerado já sai no estilo).
- Hooks de git.
- `rubocop-rails` e outros plugins de framework.

## Alternativas descartadas

- **Standard (`standardrb`):** não deixa ajustar regras; o Boto usa 120
  colunas e o time do usuário pode querer outras.
- **Copiar a configuração inteira para cada solution:** as exclusões
  mudam com o layout do Boto (o `src/` da 0048 foi um exemplo); com o
  `inherit_gem`, elas sobem com a versão.
- **Uma gem `boto-rb-rubocop` só com a configuração:** mais uma gem para
  publicar, por um arquivo YAML; a `boto-rb-cli` já está em toda solution.
- **Ligar o grupo `Metrics`:** a regra de tamanho do `clean-code.md` pede
  avaliação, não um limite; um cop que falha a CI numa classe de 101 linhas
  vira `rubocop:disable` espalhado.
