# 0066: corpo de formulário HTML no endpoint

Status: aprovada

## Problema

A proposta 0065 trouxe o `redirect_to` para o padrão POST, redirect e GET: o
formulário HTML faz POST no endpoint, que responde 303. Só que um formulário
sem JavaScript manda o corpo como `application/x-www-form-urlencoded`, e o core
lê o `body` só em JSON (ou em `multipart/form-data`, quando o schema tem
`Boto::FormFile`). Com outro tipo, o `Boto::RequestBody.parse` devolve `{}` e o
schema responde 422 com "is required" em cada campo. O login do exemplo
`kitchen` (proposta 0064) para nesse ponto.

Não dá para aceitar o formulário em todo endpoint com `body`. Um POST
urlencoded é um "simple request" para o navegador: outro site manda sem
preflight do CORS. Hoje uma API autenticada por cookie que só aceita JSON fica
protegida de CSRF por isso, mesmo sem o `:csrf`. Aceitar formulário em todo
lugar abriria esse caminho sem aviso.

## API pública

```ruby
# apps/kitchen/src/endpoints/login/create.rb
class Kitchen::Login::Create < Boto::Endpoint
  post "/login"
  skip :auth
  rate_limit limit: 5, period: 60, key: :email
  body Kitchen::LoginInputSchema, form: true   # aceita JSON e x-www-form-urlencoded
  redirects

  def call(body:)
    # body é o mesmo Kitchen::LoginInputSchema, venha de onde vier
  end
end
```

```erb
<form method="post" action="/login">
  <input type="hidden" name="authenticity_token" [value]="authenticity">
  <input name="email" type="email">
  <input name="password" type="password">
  <button>Entrar</button>
</form>
```

- `body Schema, form: true`: o endpoint passa a aceitar
  `application/x-www-form-urlencoded` além de JSON. O padrão é `form: false`,
  e um endpoint sem a opção fica como hoje.
- Os campos chegam como texto e passam pela mesma conversão dos params da
  query e dos campos do multipart: `"12"` vira `Integer`, `"true"` vira
  `Boto::Boolean`, `"9.90"` vira `BigDecimal`. Erro dá o mesmo 422.
- Os nomes seguem o parser do Rack: `tags[]=a&tags[]=b` vira lista e
  `address[city]=X` vira objeto, que o schema aninhado converte.
- Campos que o schema não declara, como o `authenticity_token`, são
  descartados, como já acontece no JSON.
- Uma caixa de seleção desmarcada não é enviada: o campo `Boto::Boolean`
  precisa de `required: false` (desmarcada chega `nil`). A página do guia
  diz isso.
- `form: true` com um campo `Boto::FormFile` no schema é recusado no boot:
  esse endpoint já aceita `multipart/form-data`, que é o formulário com
  arquivo.

Assinatura: `body(schema, form: false)`. O `Entry` ganha `form_body?`.

## Estrutura

Gem `boto-rb` (core):

- `lib/boto/http/form_body.rb` (`Boto::FormBody`): lê o corpo urlencoded.
  Quando outro middleware (o `:csrf`) já leu o formulário pelo
  `Rack::Request#POST`, reaproveita o `rack.request.form_hash`, porque o
  `rack.input` não volta ao começo. Senão, confere o `CONTENT_LENGTH` contra o
  limite do `RequestBody` (1 MiB), lê no máximo esse tanto e chama o
  `Rack::Utils.parse_nested_query`. Erros de parse do Rack viram 400; corpo
  acima do limite, 413.
- `endpoint/dsl` (o `body`): a opção `form:` e a recusa com `FormFile`.
- `http/app/request_input.rb`: `body_args` escolhe pelo tipo do corpo; com
  `form_body?` e tipo urlencoded, usa o `FormBody`. JSON segue o caminho de
  hoje.
- `openapi/operation.rb`: o `requestBody` ganha
  `application/x-www-form-urlencoded` com o mesmo schema, ao lado do
  `application/json`.

Gem `boto-rb-cli`: o cliente TypeScript continua mandando JSON; o tipo novo no
OpenAPI não muda o código gerado (teste garante).

Exemplo `kitchen`: o login usa `form: true`.

## Fase do roadmap

2.x, junto com a 0065 e os exemplos (proposta 0056). Entra na mesma minor do
redirect.

## Performance

- Boot: o `Entry` guarda `form_body?`, um booleano.
- Por request: nada muda para quem não declara `form: true`. Com a opção, uma
  comparação do `CONTENT_TYPE` escolhe o leitor; o JSON segue igual. O
  urlencoded aloca o hash do Rack, como o multipart já faz.
- Fora do caminho medido pelo benchmark (nenhum cenário usa formulário); o
  `db_schema` confirma que o JSON não muda.

## Segurança

- **CSRF:** o default `form: false` mantém a proteção implícita das APIs que
  só aceitam JSON. Quem liga `form: true` num projeto que autentica por cookie
  precisa do `:csrf`; o `boto check` avisa sobre endpoint com `form: true`
  num projeto com `:sessions` e sem `:csrf`, ou com `skip :csrf`.
- **Tamanho:** 1 MiB, o mesmo limite do JSON. Quando o `:csrf` já leu o
  formulário, valeu o limite do Rack (4 MiB, `RACK_QUERY_PARSER_BYTESIZE_LIMIT`),
  como hoje.
- **Profundidade e quantidade de campos:** os limites do parser do Rack
  (`param_depth_limit`, `RACK_QUERY_PARSER_PARAMS_LIMIT`).
- Senha no corpo nunca vai para log nem para trace: o `:telemetry` não lê o
  corpo.

## Compatibilidade

Minor, sem quebra: `form:` é opcional e o default mantém o comportamento.
CHANGELOG, seção `Added`: "`body Schema, form: true` aceita
`application/x-www-form-urlencoded` (formulário HTML sem JavaScript), com a
mesma conversão dos params; documentado no OpenAPI".

## Testes planejados

Core (`gems/boto-rb`):

- `form: true`: POST urlencoded chega convertido (`Integer`, `Boto::Boolean`,
  `BigDecimal`, lista com `[]`, objeto aninhado); campo errado dá 422 com o
  nome do campo; campo não declarado é descartado.
- `form: true` com JSON segue funcionando.
- Sem `form:`, um POST urlencoded responde como hoje.
- O `rack.request.form_hash` já preenchido é reaproveitado (corpo lido uma
  vez), e o `:csrf` com o `authenticity_token` no formulário passa (teste na
  `boto-rb-security`).
- `CONTENT_LENGTH` acima de 1 MiB dá 413; corpo malformado dá 400.
- `form: true` com `FormFile` levanta no boot.
- OpenAPI: os dois tipos no `requestBody`; sem `form:`, só JSON.

CLI (`gems/boto-rb-cli`): o aviso do `boto check`; o cliente TypeScript de
uma operação com os dois tipos é igual ao de hoje.

Exemplo `kitchen`: o POST nativo do login (já escrito, hoje falha com 422).

## Alternativas descartadas

- **Aceitar formulário em todo endpoint com `body`:** abre CSRF em APIs que
  autenticam por cookie e contam com o preflight do JSON.
- **Aceitar só quando o projeto tem `:csrf`:** regra implícita; o mesmo
  endpoint mudaria de contrato ao ligar um plugin.
- **Login como ação da view (`call_endpoint` e `browser.navigate`):** resolve o
  exemplo, mas deixa sem saída o POST, redirect e GET que a 0065 promete.
- **Ler pelo `Rack::Request#POST` sempre:** sem o limite de 1 MiB do Boto
  quando nenhum middleware leu antes.
- **Nova DSL `form Schema` ao lado de `body`:** duplicaria o schema, o
  `call(body:)` e as regras do 422.
