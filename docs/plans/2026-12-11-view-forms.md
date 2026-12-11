# Plano: formulários na view, `content` e `model`, `prop` e kits de UI

Proposta: [0069](../proposals/0069-view-forms.md) (aprovada).

Status: concluído

## Objetivo

Entregar, em quatro fases que podem sair em versões separadas:

1. `prop` no lugar de `input` no `Boto::Component`.
2. Os formulários na view: `form`, `submit`, `reset` e os helpers de campo.
3. `content` (conteúdo filho) e `model` nos componentes.
4. Os kits de UI: componentes vindos de gems.

## Fora de escopo

- Tudo o que a proposta lista em "Fora de escopo": erros sem JavaScript,
  campos aninhados ao lado da linha, upload, grupo de radio, gerador de
  formulário, kit oficial, slots com nome e comando de cópia.
- **Antes da versão sair:** migrar os exemplos e o tutorial para `prop` e
  para o `form`. Os exemplos e o `site/_tutorial/` usam as gems publicadas,
  e uma API ainda não publicada quebra o `examples.yml`. Esse trabalho fica
  no passo "Depois da versão".

## Fatos do código que o plano segue

- `input` é declarado em `gems/boto-rb-web/lib/boto/component.rb`
  (`input`, `build`, `coerce_inputs`) e `lib/boto/component/definition.rb`
  (`Definition::Input`, `add_input`, `input_names`).
  - Quem lê: `renderer.rb`, `snapshot/inputs.rb`, `snapshot.rb`,
    `compiler/module_writer/tag_js.rb`, `compiler/type_scope.rb`,
    `compiler/analysis/deps.rb`, `layouts/component_tags.rb`,
    `dispatcher.rb`, `source_check.rb` e `view.rb`.
  - Os nomes internos (`@inputs`, `data-inputs`, `"i"` no snapshot) ficam
    como estão: a proposta só troca a DSL e as mensagens.
- **Restrições do schema:** só são legíveis pelo `json_schema` do tipo
  (`minimum`, `maximum`, `minLength`, `maxLength`, `pattern`, `enum`,
  `x-boto-scale`). `Boto::Schema.fields` dá o `Field` com `declared_type` e
  `type`.
- **Endpoint:** `Klass.route` devolve `["POST", "/dishes"]`, e
  `Klass.body_schema` o schema do corpo.
- **Template:** o texto entra em `compiler/analysis.rb#call`
  (`Template.parse(File.read(@path))`). É ali que a passagem dos helpers
  entra.
- **Runtime:** `runtime/component.js` (`mountComponent`, `syncChildInputs`,
  `setInputs`), `runtime/scope.js` (`setModel`) e `runtime/events.js`
  (`assignModel`). O `scripts/size.js` limita a 16384 bytes em gzip.
- **Registro:** `Registry.from_namespace` varre só o namespace do projeto.
  `Runtime.build` o monta a partir do `AppExtension#call(builder)`.
- **Gems por projeto:** o `Gemfile.projects` põe as gems de cada projeto no
  grupo `boto_project_<nome>`. O `Bundler.definition.dependencies` dá os
  grupos de cada gem em tempo de execução, sem ler o `Gemfile`.
- **Descoberta em gems:** `Boto::Templates` usa
  `Gem.find_latest_files("boto/templates/*/template.rb")`; os kits seguem o
  mesmo modelo com `boto/ui/*/ui.rb`.

## Comandos

- `boto-rb-web`:
  - `cd gems/boto-rb-web && bundle exec rake test`, com `RUBY_YJIT_ENABLE=1`
    e sem;
  - JS: `npm test`;
  - orçamento: `node scripts/size.js`;
  - e2e: `npm run e2e`.
- `boto-rb-cli`: `cd gems/boto-rb-cli && bundle exec rake test`.
- `boto-rb` (core): `cd gems/boto-rb && bundle exec rake test`.

## Fase 1: `prop`

### 1. `prop` no componente e `input` depreciado

- **Objetivo:**
  - `Boto::Component.prop(name, type, required: false, **constraints)`, com
    o mesmo corpo do `input` de hoje.
  - `input` vira um alias que chama `prop` e avisa uma vez por classe, em
    development e test (`Boto.env`; confirme na task como o core expõe o
    ambiente), pelo `Warning.warn`:
    `"<arquivo>:<linha>: input is deprecated, use prop :<nome> (removed in 3.0)"`.
    O arquivo e a linha vêm de `caller_locations`.
  - As mensagens que falam do que o componente recebe passam a dizer
    `prop`:
    - `component.rb`: `"missing input: X"` vira `"missing prop: X"`;
    - `snapshot/inputs.rb`: `"is not an input"` vira `"is not a prop"`;
    - `source_check.rb`: `MISSING_PARAM` e `UNKNOWN_INPUT`;
    - `dispatcher.rb`: o 422 do `mount`.
  - O protocolo (`"inputs must be an object"`) e o snapshot não mudam.
- **Arquivos:** `lib/boto/component.rb`, `lib/boto/component/definition.rb`,
  `lib/boto/web/snapshot/inputs.rb`, `lib/boto/web/source_check.rb`,
  `lib/boto/web/dispatcher.rb`, `test/boto/component_test.rb` e os testes
  que conferem essas mensagens.
- **Testes:**
  - `prop` declara, coage, tem default e é só leitura;
  - `input` funciona igual e avisa uma vez por classe, com arquivo e linha;
  - não avisa fora de development e test;
  - as mensagens novas.
- **Depende de:** nada.

### 2. Os testes e a fixture do e2e passam a `prop`

- **Objetivo:** trocar `input :` por `prop :` nos 16 arquivos de `test/` da
  `boto-rb-web`, sem mudar mais nada, para a suíte não encher de avisos.
- **Arquivos:**
  - `test/boto/component/source_test.rb`, `test/boto/component_test.rb`
    (fora os testes do alias), `test/boto/web/registry_test.rb` e
    `test/boto/web/snapshot_test.rb`;
  - `test/e2e/fixture/apps/shop/src/components/{badge,counter}.rb`;
  - `test/support/dispatch/{badge,live_badge}.rb`,
    `test/support/expression_cart.rb`, `test/support/preview/tag.rb` e
    `test/support/shop/src/components/stock_badge.rb`;
  - `test/support/styles/project/src/views/_components/styled_cart.rb` e
    `test/support/styles/tailwind/src/views/_components/styled_badge.rb`;
  - `test/support/templates/{renderer_badge,renderer_price,scoped_badge}.rb`.
- **Testes:** a suíte inteira passa e não imprime o aviso de `input`. O
  `npm run e2e` passa.
- **Depende de:** 1.

### 3. O `boto check` avisa sobre `input`

- **Objetivo:**
  - Novo `Boto::CLI::Warnings::DeprecatedInput`, no formato de
    `SecretState`: lê os componentes e as views pelo `ViewSource` (Prism),
    acha as chamadas `input` e devolve uma linha por declaração
    (`"<arquivo>:<linha>: input is deprecated, use prop"`).
  - Entra na lista `source_warnings` do `WebProject`.
  - O gerador de componente não escreve `input` hoje
    (`templates/generate/component/file.rb.erb`), então não muda. Um teste
    confirma.
- **Arquivos:** `gems/boto-rb-cli/lib/boto/cli/warnings/deprecated_input.rb`,
  `gems/boto-rb-cli/lib/boto/cli/warnings/web_project.rb` e o teste espelhado
  em `gems/boto-rb-cli/test/`.
- **Testes:** um componente com `input` gera o aviso com arquivo e linha;
  com `prop` não gera; o componente gerado pelo `boto g component` não tem
  `input`.
- **Depende de:** nada (lê o código-fonte, sem carregar a gem).

## Fase 2: formulários

### 4. `EndpointError#errors`

- **Objetivo:**
  - `Boto::View::EndpointError.new(status, messages, errors = {})`, com o
    leitor `errors`: um Hash de `param => [mensagens]`.
  - O `messages_of` de `component.rb` passa a montar também esse Hash a
    partir de `error.errors` (`{ param:, message: }`). Um erro sem `param`,
    como o `detail` de um 409, fica só em `messages`.
- **Arquivos:** `lib/boto/view.rb`, `lib/boto/component.rb` e os testes.
- **Testes:**
  - um 422 com dois params e duas mensagens no mesmo param;
  - um 409 com `errors` vazio;
  - `messages` igual ao de hoje.
- **Depende de:** nada.

### 5. `form` na view

- **Objetivo:**
  - `Boto::View.form(name, endpoint, store: nil)`, em `lib/boto/view/form.rb`
    (`Boto::View::Form`, um por `form`, guardado na `Definition` da view).
  - O endpoint precisa ter `body_schema` e verbo `POST`, `PUT`, `PATCH` ou
    `DELETE`; senão, `ArgumentError` no boot.
  - Para cada campo escalar do primeiro nível do `body_schema.fields` (o
    `declared_type` não é Array nem `Boto::Schema`), a view ganha:
    - um `state` com o mesmo tipo construído do campo (`field.type`),
      `required: false` e o `store:`;
    - um `state :<campo>_error, String, required: false`.
  - O form ganha `state :<nome>_errors, [String], default: []`.
  - Para isso, a `Definition` aceita um `State` com o tipo já construído:
    um caminho interno, sem mudar a DSL `state`.
  - **Campo com nome de segredo:** `password`, `token`, `secret`, `api_key`
    e afins, pela mesma regra do `warnings/secret_state.rb` do CLI, copiada
    numa constante da `boto-rb-web`, com um comentário apontando o
    original. Levanta `ArgumentError` com o nome do campo.
  - `Form` guarda os campos: nome, `Field` e `json_schema` do tipo, para a
    reescrita do template.
- **Arquivos:** `lib/boto/view/form.rb`, `lib/boto/view.rb`,
  `lib/boto/component/definition.rb` e `test/boto/view/form_test.rb`.
- **Testes:**
  - os states criados, com tipo e restrições;
  - listas e schemas aninhados ignorados;
  - o `store:` repassado;
  - recusa de segredo, de endpoint sem `body` e de endpoint `GET`;
  - nome repetido com um state existente levanta, como hoje.
- **Depende de:** nada.

### 6. `submit` e `reset`

- **Objetivo:**
  - `submit(name, **extra)` em `lib/boto/view/form_submission.rb`, incluído
    na `Boto::View`:
    - limpa os `*_error` e o `<nome>_errors`;
    - monta o body com os states dos campos e o `extra`;
    - chama `call_endpoint(endpoint, body:)` e devolve o retorno.
  - Num `EndpointError` 422:
    - cada `param` que é campo do form vai para o `<campo>_error`, com a
      primeira mensagem;
    - o resto vai para `<nome>_errors`, como `"<param> <mensagem>"`;
    - chama `browser.focus("#<nome>_<primeiro campo inválido na ordem do schema>")`;
    - devolve `nil`.
  - Os outros erros sobem como hoje.
  - `reset(name)` volta os campos ao default e limpa os erros.
- **Arquivos:** `lib/boto/view/form_submission.rb`, `lib/boto/view.rb` e
  `test/boto/view/form_submission_test.rb`, com uma view e um endpoint de
  teste em `test/support/forms/`.
- **Testes:**
  - sucesso;
  - 422 com erro de campo e erro aninhado (`items[0].quantity`);
  - foco no primeiro campo inválido (o comando na fila do `browser`);
  - 409 sobe;
  - `reset`.
- **Depende de:** 4 e 5.

### 7. A passagem dos helpers: `form`, `label`, `error`, `errors` e `submit`

- **Objetivo:**
  - `Boto::Web::Compiler::FormHelpers.rewrite(source, path:, view:)`,
    chamada em `compiler/analysis.rb#call` antes do `Template.parse`, só
    quando a classe é uma `Boto::View` com `form`.
  - **Ler as chamadas:** acha `<%= form :x, ... do |f| %>` até o `<% end %>`
    correspondente e os `<%= f.<helper> ... %>` dentro dele, com o Prism.
    Os argumentos são lidos como literal, constante ou nome de state; o
    resto é erro.
  - **Linhas:** cada trecho reescrito ocupa o mesmo número de linhas do
    original, completando com quebras de linha dentro da tag.
  - **Desvio decidido na execução:** o core não aceita `_method` e o
    template da view não tem o `SCRIPT_NAME`. Como o envio sem JavaScript
    está fora de escopo (o `submit.prevent` sempre manda pela ação), o
    `<form>` sai com `method="post"` e sem `action`. Isso volta quando a
    proposta de erros sem JavaScript entrar.
  - **O `form`:**
    - `<form method="post" [attr.action]="..." (submit.prevent)="acao()">`
      mais o `<input type="hidden" name="authenticity_token"
      [attr.value]="csrf_token">`;
    - o `action` leva o `SCRIPT_NAME`. Confira na task como uma view lê o
      prefixo do projeto (o layout tem o `SCRIPT_NAME` para o
      `asset_path`). Se a view não tiver, exponha um leitor `base_path` no
      contexto do template, com teste;
    - o método HTTP real vai no campo `_method` quando não é `POST`, se o
      core já aceitar `_method`; senão, só `POST` nesta fase, com a recusa
      no `form` (task 5) e uma nota no plano.
  - **Os helpers:**
    - `f.label :c, "Texto"` vira `<label for="<form>_<c>">`;
    - `f.error :c` vira o `<p id="<form>_<c>-error" [hidden]="c_error.nil?"><%= c_error %></p>`;
    - `f.errors` vira a `<ul role="alert">` com um `each` sobre `<form>_errors`;
    - `f.submit "Texto"` vira o `<button type="submit">`.
  - **Erros**, com arquivo e linha: `form` sem `form` na view, `f.*` fora
    do bloco, `form` aninhado, argumento que não é literal, constante ou
    state, campo desconhecido e um `Boto::Helper` do projeto com o nome
    `form`.
- **Arquivos:** `lib/boto/web/compiler/form_helpers.rb`,
  `lib/boto/web/compiler/analysis.rb` e
  `test/boto/web/compiler/form_helpers_test.rb`.
- **Testes:** o HTML de cada helper, o número de linhas mantido e cada erro.
- **Depende de:** 5.

### 8. `f.input`, `f.textarea` e `f.checkbox` com os atributos do schema

- **Objetivo:**
  - `lib/boto/web/compiler/form_helpers/attributes.rb`: os atributos a
    partir do campo e do `json_schema` do tipo:
    - `required` do campo obrigatório, nunca no checkbox;
    - `type`: `number` para `Integer` e `BigDecimal`, `checkbox` para
      `Boto::Boolean`, `date` para `Date`, `datetime-local` para `Time`,
      `text` para o resto;
    - `min`/`max` de `minimum`/`maximum`, `minlength`/`maxlength` de
      `minLength`/`maxLength` e `pattern`;
    - `step` de `x-boto-scale` (`0.01` com escala 2).
  - Todo campo ganha `name`, `id="<form>_<c>"`, `[(model)]="c"`,
    `[attr.aria-invalid]` e `aria-describedby`.
  - Os atributos passados vencem; `required: false` tira o `required`.
  - O `f.textarea` não tem `type`. O `f.checkbox :c, "Rótulo"` vira o
    `<label>` em volta do `<input type="checkbox">`.
- **Arquivos:** `lib/boto/web/compiler/form_helpers/attributes.rb`,
  `lib/boto/web/compiler/form_helpers.rb` e
  `test/boto/web/compiler/form_helpers/attributes_test.rb`.
- **Testes:** cada tipo (`Integer`, `BigDecimal` com escala, `Boolean`,
  `Date`, `Time`, `String` com `max:` e `pattern:`), atributo passado
  vencendo, o checkbox sem `required` e um `[(model)]` escrito à mão no
  mesmo campo dando erro.
- **Depende de:** 7.

### 9. `f.select`

- **Objetivo:** `lib/boto/web/compiler/form_helpers/options.rb`.
  - Uma constante (Hash, Array de pares ou Array de valores) é lida no boot
    (`Object.const_get`) e vira as `<option>` escapadas.
  - Um state com `value:` e `label:` vira um `<% state.each do |item| %>`
    com `<option [attr.value]="item.value">`.
  - `prompt:` vira a primeira `<option value="">`.
  - O `<select>` ganha `name`, `id`, `required` e `[(model)]`.
- **Arquivos:** `lib/boto/web/compiler/form_helpers/options.rb`,
  `lib/boto/web/compiler/form_helpers.rb` e o teste espelhado.
- **Testes:** os três formatos de constante, o state, o `prompt:`, o escape
  e uma constante inexistente dando erro.
- **Depende de:** 7.

### 10. e2e dos formulários

- **Objetivo:**
  - A fixture `test/e2e/fixture/apps/shop` ganha um endpoint `POST` com
    schema de vários tipos, uma view com `form`, o template com os
    helpers e uma ação que chama `submit`.
  - O spec `test/e2e/forms.spec.js` confere:
    - um valor inválido mostra o erro ao lado do campo, com o foco nele;
    - o campo digitado atualiza um trecho que o lê;
    - um campo obrigatório vazio é barrado pelo navegador;
    - o envio certo navega.
  - Confirma também que o `node scripts/size.js` não mudou.
- **Arquivos:** `test/e2e/fixture/apps/shop/src/...` e
  `test/e2e/forms.spec.js`.
- **Testes:** `npm run e2e`.
- **Depende de:** 6, 8 e 9.

## Fase 3: `content` e `model`

### 11. Medir o custo no runtime (parar aqui se não couber)

- **Objetivo:**
  - Implementar só a parte de JS do `content` e do `model` num ramo
    descartável, sem o Ruby:
    - o conteúdo filho redesenhado pelo dono, pelo `ownerOf`;
    - a escrita do `model` do filho levada ao `setModel` do pai.
  - Medir com o `node scripts/size.js`.
  - O resultado vai para o plano: bytes somados e se cabe nos 16 KB.
- **Se não couber:** a execução para e o usuário escolhe entre as saídas da
  proposta: enxugar o runtime, um arquivo à parte ou subir o orçamento.
- **Arquivos:** `assets/boto-web/runtime/component.js`, `scope.js` e
  `events.js`, sem commit se for descartado.
- **Depende de:** nada.

- **Resultado (medido):** cabe. 15.939 bytes antes; o `content` soma 151
  (`boto-content` congelado no redesenho do filho, reconciliado pelo do pai,
  e o `ownerOf` que pula o filho) e o `model` soma 65 (`watchModel` no
  `component.js`): 16.155 de 16.384. O JS fica como base das tasks 13 e 14.
  Atalho: um `model` decimal ainda não chega ao pai (vai cru, sem
  desidratar); a task 14 resolve.

### 12. `content` no compilador e no servidor

- **Objetivo:**
  - O `walker.rb` aceita conteúdo na tag de um componente cujo template tem
    `<%= content %>`. Um componente sem `content` com conteúdo na tag
    mantém o erro, que passa a dizer `"<x> has no <%= content %>"`.
  - O conteúdo é analisado no escopo de quem o escreveu: a view ou o
    componente pai.
  - O renderer do servidor põe o HTML do conteúdo no lugar do
    `<%= content %>` do filho, marcado como do dono
    (`data-owner`, ou o mecanismo que o `ownerOf` já usa).
- **Arquivos:** `lib/boto/web/compiler/analysis/walker.rb`,
  `lib/boto/web/compiler/template.rb` (o `content` como nó), `renderer.rb`,
  `renderer/erb_source.rb` e os testes espelhados.
- **Testes:**
  - o HTML com conteúdo;
  - um state da view lido no conteúdo e uma ação no conteúdo resolvidos na
    view;
  - o erro sem `content`;
  - `f.label`, `f.input` e `f.error` no conteúdo de um componente dentro do
    `form` (o padrão `Field` do shadcn/ui): os mesmos atributos de fora, com
    o `[(model)]` no state da view, sem o erro de `f.*` fora do bloco.
- **Depende de:** 11, se coube.

### 13. `content` no navegador

- **Objetivo:**
  - A parte de JS da task 11, pronta: o redesenho do filho preserva o
    conteúdo, e o do dono atualiza só o conteúdo.
  - O `module_writer` emite o conteúdo no escopo do dono.
- **Arquivos:** `assets/boto-web/runtime/component.js`,
  `compiler/module_writer/tag_js.rb`, `test/js/runtime/` e um spec e2e
  `test/e2e/content.spec.js`.
- **Testes:**
  - JS: o filho redesenhado mantém o conteúdo;
  - e2e: um card com um botão que chama a ação da view e um texto que segue
    um state da view;
  - o `size.js` dentro do limite.
- **Depende de:** 12.

### 14. `model` no componente

- **Objetivo:**
  - `Boto::Component.model(name, type, **constraints)`: um state que a tag
    pode ligar com `[(model)]`. No máximo um por componente.
  - O `walker.rb` aceita `[(model)]` na tag de um componente com `model` (o
    `check_model!` confere o state do pai) e recusa em um componente sem
    `model`.
  - **No navegador:** quando o filho grava o `model`, o runtime chama o
    `setModel` do pai com o valor; quando o pai muda o state, o filho
    recebe como uma `prop`.
  - **Numa ação do filho no servidor:** a resposta leva a mudança ao state
    do pai, pelo mesmo caminho de um `emit`. Confira na task como o
    dispatcher devolve as mudanças do pai.
  - O valor passa pela coerção do state do pai.
- **Arquivos:** `lib/boto/component.rb`, `lib/boto/component/definition.rb`,
  `compiler/analysis/walker.rb`, `module_writer/tag_js.rb`, `dispatcher.rb`,
  `assets/boto-web/runtime/{component,scope,events}.js`, os testes Ruby e
  JS e `test/e2e/model.spec.js`.
- **Testes:**
  - o filho digita e o state da view muda; a view muda e o filho recebe;
  - uma ação do filho grava o `model` e a view vê;
  - a coerção;
  - os erros (`[(model)]` sem `model`, dois `model`);
  - o `size.js`.
- **Depende de:** 11, se coube.

### 15. `as:` nos helpers de formulário

- **Objetivo:**
  - `f.input`, `f.textarea`, `f.select` e `f.checkbox` com
    `as: "seletor"` geram a tag do componente com `[(model)]` no state do
    campo.
  - Passam como `prop` só o que o componente declara, entre `name`, `id`,
    `type`, `required`, `min`, `max`, `minlength`, `maxlength`, `step`,
    `pattern`, `options` e `error` (este ligado ao `<campo>_error`).
  - `f.submit "Texto", as: "seletor"` põe o texto como conteúdo.
  - **Erros:** seletor que não é componente, componente sem `model` (fora o
    `f.submit`) e `f.submit` com um componente sem `content`.
- **Arquivos:** `lib/boto/web/compiler/form_helpers.rb`,
  `form_helpers/attributes.rb` e os testes.
- **Testes:** a tag gerada com só as `prop` declaradas, cada erro e um e2e
  com um componente de input de teste.
- **Depende de:** 8, 13 e 14.

## Fase 4: kits de UI

### 16. `Boto::Web::UI`: declarar e descobrir kits

- **Objetivo:** `lib/boto/web/ui.rb`.
  - `Boto::Web::UI.define(name, prefix: nil)` registra o kit com a pasta do
    `ui.rb` como raiz.
  - `UI.load(find_files: Gem.method(:find_latest_files))` carrega os
    `boto/ui/*/ui.rb`, com realpath e sem repetir, como o `Boto::Templates`.
  - `UI.for_project(name, dependencies: -> { Bundler.definition.dependencies })`
    devolve só os kits cujas gems estão no grupo `boto_project_<name>`. O
    nome da gem é o da `Gem::Specification` que contém o `ui.rb`.
  - Prefixo `boto` é recusado.
- **Arquivos:** `lib/boto/web/ui.rb`, `test/boto/web/ui_test.rb` e um kit de
  teste em `test/support/kits/boto-ui-testkit/lib/boto/ui/testkit/`
  (`ui.rb`, um card com `content`, um input com `model`, um hook e um
  `application.css`).
- **Testes:**
  - o kit é achado pelo `find_files` injetado;
  - o filtro pelo grupo do projeto, com dependências falsas;
  - o prefixo;
  - a recusa de `boto`.
- **Depende de:** 13 e 14 (o kit de teste usa `content` e `model`).

### 17. Os componentes do kit no registro

- **Objetivo:**
  - Os componentes do kit carregam sob `Boto::UI::<Nome>::Components`, com
    um loader Zeitwerk próprio da pasta `src/components` do kit, montado uma
    vez.
  - O `Registry.from_namespace` ganha `kits:`: os componentes dos kits
    entram ao lado dos do projeto, com o seletor `<prefixo>-<selector>`
    quando há prefixo.
  - Um seletor repetido (projeto e kit, ou dois kits) levanta
    `RegistryError` com as duas classes e as gems.
  - O `TemplateLocator` acha o template e o `.css` de um componente de kit
    em `src/views/_components/` da gem.
  - O `Runtime.build` recebe os kits do projeto. O nome do projeto vem do
    builder; confira na task onde ele está (`project_layout` ou o
    namespace).
- **Arquivos:** `lib/boto/web/registry.rb`, `template_locator.rb`,
  `runtime.rb`, `app_extension.rb`, `ui.rb` e os testes.
- **Testes:**
  - o card do kit de teste renderiza com o template e o CSS da gem;
  - o prefixo no seletor;
  - a colisão;
  - um projeto sem a gem no grupo não vê o kit.
- **Depende de:** 16.

### 18. Hooks e CSS do kit

- **Objetivo:**
  - `hooks.rb` serve os hooks de cada kit em `/boto-web/hooks/<kit>/<nome>`.
  - `stylesheet.rb` põe o `src/assets/application.css` de cada kit no CSS do
    projeto.
    - Com Tailwind, logo depois do `@import "tailwindcss"`, mais um
      `@source "<pasta do kit>"`.
    - Sem Tailwind, no começo, como CSS comum.
  - Um kit com classe do Tailwind (`@apply` ou o `@import`, a regra do
    `TAILWIND_ONLY`) num projeto sem a `tailwindcss-ruby` levanta no boot
    com a mensagem de como ligar.
- **Arquivos:** `lib/boto/web/hooks.rb`, `stylesheet.rb`, `tailwind.rb` e os
  testes.
- **Testes:** o hook servido com `nosniff`, o CSS com e sem Tailwind, o
  `@source` e o erro sem Tailwind.
- **Depende de:** 17.

### 19. `boto plugin new --ui`

- **Objetivo:**
  - `boto plugin new <gem> --ui <nome> [--prefix p]` gera, em
    `templates/plugin/ui/`:
    - o `lib/boto/ui/<nome>/ui.rb`;
    - um componente de exemplo com template e CSS;
    - `src/assets/hooks/.keep` e `src/assets/application.css`;
    - um teste com `Boto::Component.render`.
  - `--prefix` sem `--ui` é recusado, como o `--http` sem `--template`.
  - O gemspec gerado depende de `boto-rb-web`.
- **Arquivos:** `gems/boto-rb-cli/lib/boto/cli/commands/plugin.rb`,
  `generators/plugin_scaffold.rb`, `templates/plugin/ui/**` e os testes.
- **Testes:** os arquivos gerados, a recusa do `--prefix` sozinho e um teste
  que roda o teste do kit gerado.
- **Depende de:** 16.

### 20. `boto check` com kits e e2e do kit

- **Objetivo:**
  - O `boto check` lista os kits ativos em cada projeto web (uma linha
    informativa) e mostra a colisão de seletores como falha.
  - Um e2e com o kit de teste declarado na fixture confere:
    - o card com conteúdo que chama a ação da view;
    - o input do kit com `[(model)]`;
    - um `f.input ..., as:` do kit;
    - o hook do kit carregado.
- **Arquivos:** `gems/boto-rb-cli/lib/boto/cli/commands/check.rb`,
  `warnings/web_project.rb`, a fixture do e2e (Gemfile com a gem do kit por
  `path:`) e `test/e2e/kit.spec.js`.
- **Testes:** o teste do `boto check` e `npm run e2e`.
- **Depende de:** 17, 18 e 15.
- **Desvio decidido na execução:** a fixture do e2e não tem `Gemfile`
  próprio (o e2e roda com o bundle da raiz), então o kit de teste entra no
  `Gemfile` da raiz, no grupo `:boto_project_shop`, o mesmo que o
  `boto bundle` daria ao projeto. Todo `RegistryError` passa a ser falha no
  `boto check`, como já é no boot.

## Fechamento de cada fase

Cada fase fecha antes da próxima:

- a suíte inteira com YJIT ligado e desligado, mais `npm test` e
  `npm run e2e`;
- o `CHANGELOG.md` no `[Unreleased]`:
  - fase 1: `Deprecated` (`input`) e `Added` (`prop`);
  - fase 2: `Added` (`form`, `submit`, `reset`, os helpers e o
    `EndpointError#errors`);
  - fase 3: `Added` (`content`, `model` e o `as:`);
  - fase 4: `Added` (kits e `boto plugin new --ui`);
- o site em en e pt-BR (`.claude/rules/docs-site.md`):
  - fase 1: o guia de views com `prop` e a nota do `input` depreciado;
  - fase 2: a seção de formulários e a referência dos helpers;
  - fase 3: as seções de `content` e `model`;
  - fase 4: a seção de kits (com o exemplo de campos agrupados, como o
    `Field` do shadcn/ui: `content`, o inválido por `:has([aria-invalid])`
    e o label e o erro pelos helpers), a referência do `Boto::Web::UI` e o
    `--ui` em `reference/cli.md`;
  - a prova do site;
- sem benchmark: nada disso toca o roteador, o dispatch de endpoint nem os
  params. O `web_page` e o `web_action` rodam na fase 3, porque o render dos
  filhos muda.

## Depois da versão

Com a versão publicada (skill `release`), um commit por item:

- **Exemplos para `prop`:** `examples/store/.../buy_button.rb` e
  `examples/kitchen/.../{dish_picker,order_card}.rb`.
- **Tutorial para `prop`:** o capítulo 9 (`site/getting-started/09-frontend.md`
  nas duas línguas e `site/_tutorial/09-frontend/`), rodado de novo pelo
  `site/_tutorial/replay.sh`, com o `output.txt` novo.
- **`kitchen` com o `form`**, na fase 2:
  - a página de novo pedido com o campo da mesa e o `submit` com os itens;
  - a página de cadastro de prato com os tipos de campo;
  - o smoke e os testes do exemplo.
- **Skill `sync-claude-context`:** o `CLAUDE.md` (template web, `prop`,
  `form`, kits) e o `.claude/`.
