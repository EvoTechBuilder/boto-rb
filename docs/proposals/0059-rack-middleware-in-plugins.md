# 0059: middleware Rack no `config/plugins.rb` (`plugin.rack`)

Status: em revisão

## Problema

O contrato HTTP do Boto é o Rack 3, mas um projeto não consegue ligar um
middleware Rack. O `config/plugins.rb` só aceita plugins do Boto
(`plugin.use :nome`). O `app.middleware` e o `middleware` do endpoint só
aceitam subclasses de `Boto::Middleware` e recusam o resto no boot
(`MIDDLEWARE_CLASS_MESSAGE`). Para usar `Rack::Deflater`, `Rack::ETag`,
`rack-attack` ou `rack-mini-profiler`, hoje é preciso reescrever o
middleware como `Boto::Middleware` ou como plugin, sem ganho nenhum.

## API pública

```ruby
# apps/pedidos/config/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :hosts
  plugin.rack Rack::Deflater,
              if: ->(_env, _status, headers, _body) { headers["content-type"] != "text/event-stream" }
  plugin.rack Rack::ETag
  plugin.use :cors, origins: %w[https://painel.loja.com]
  plugin.use :auth, strategy: :jwt
end
```

```ruby
# apps/pedidos/config/environments/development/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.rack Rack::Deflater   # troca os argumentos e mantém a posição
  plugin.remove Rack::ETag     # tira do ambiente
  plugin.rack Rack::MiniProfiler   # só neste ambiente: entra no fim dos globais
end
```

Assinaturas, em `Boto::Plugin::Declarations`:

```ruby
plugin.rack(middleware_class, *args, **options, &block)  # => Declarations
plugin.remove(name_or_class)                             # passa a aceitar a classe
```

Comportamento:

- **Como um middleware Rack comum:** o Boto chama
  `middleware_class.new(app, *args, **options, &block)` uma vez, no boot, e
  depois só `#call(env)`. Vale qualquer classe que siga o Rack 3, de gem ou
  do próprio projeto.
- **Ordem das linhas:** o middleware entra na pilha na posição da linha,
  entre os plugins globais, como um `plugin.use`.
- **Sempre global:** roda antes do roteamento, então também vale para 404,
  405 e preflight. Não existe `skip` no endpoint, porque antes do
  roteamento não se sabe qual endpoint vem depois. Um middleware declarado
  depois de um plugin de endpoint (`:auth`, `:rate_limit`) continua global,
  como já acontece hoje com os plugins globais.
- **Identidade e ambientes:** a classe identifica a declaração. Num arquivo
  de ambiente, `plugin.rack` da mesma classe troca todos os argumentos (não
  dá para mesclar posicionais) e mantém a posição; uma classe que só o
  ambiente declara entra no fim. `plugin.remove Classe` tira do ambiente. A
  mesma classe duas vezes no mesmo arquivo é erro no boot, com arquivo e
  linha.
- **Fronteira de erro:** uma exceção levantada pelo middleware cai no
  `Boto::ErrorBoundary`, como nos plugins, e vira a resposta JSON de erro
  do projeto (500 logado uma vez). Quem está antes dele na pilha sempre
  recebe a tripla.
- **Telemetria:** com o `:telemetry` antes dele, o middleware ganha um span
  `plugin` com o próprio tempo (sem o resto da cadeia), com o nome da
  classe (`Rack::Deflater`), como os plugins do Boto pelo `wrap_plugin`.
- **Classe inválida:** uma classe cujo `new(app, ...)` falha, ou cujo
  objeto não responde a `#call`, para o boot com a mensagem, o arquivo e a
  linha do `plugin.rack`.
- **Vale onde o `config/plugins.rb` vale:** webapi, web, gateway e spa com
  `config/plugins.rb`.

## Estrutura

Tudo no core (`gems/boto-rb`):

- `Boto::Plugin::Declarations#rack`: registra a declaração na
  `Configuration` com a classe como chave; `#remove` aceita a classe.
- `Boto::Plugin::RackMiddleware` (`lib/boto/plugin/rack_middleware.rb`): um
  `Boto::Plugin` com `scope :global` que guarda a classe, os argumentos e o
  bloco, e responde ao nome (`plugin_name`) pela classe. Não chama o
  middleware por request: entrega a classe e os argumentos à `Stack`.
- `Boto::Plugin::Stack.build`: ao montar a cadeia, constrói o middleware
  Rack uma vez com o próximo app da cadeia (já com a `ErrorBoundary`). Com
  o `:telemetry`, o app interno passado ao `new` é o que mede o tempo da
  cadeia, montado também no boot.
- `Boto::Configuration`: a mescla por ambiente e a recusa de classe
  repetida ganham o caso da classe como chave.
- `boto-rb-telemetry`: o `PluginSpans` ganha a forma que mede um
  middleware Rack construído no boot (o tempo interno fica no estado da
  fiber, não numa variável compartilhada).
- Site, nas duas línguas: a seção "Middlewares Rack" no guia de plugins,
  `plugin.rack` na referência de configuração e o aviso sobre SSE com
  compressão.

## Fase do roadmap

2.x, depois da 2.0.0, antes do beta num serviço da Evo.

## Performance

- **No boot:** um `new` por middleware declarado e a cadeia montada uma
  vez, como hoje.
- **Por request:** o custo do próprio middleware mais a `ErrorBoundary` que
  todo plugin já tem. Sem `plugin.rack`, nada muda no caminho do request.
  O benchmark não deve mudar: ele não declara middleware Rack.

## Segurança

- **Código de terceiro na frente do app:** o middleware vê o request cru.
  Declarado antes do `:hosts`, roda antes da checagem de host. O guia
  recomenda declará-lo depois do `:health` e do `:hosts`, como os outros
  globais. Nada vem ligado por padrão.
- **Reactor bloqueado:** um middleware com IO síncrono bloqueia a fiber e o
  processo. O Boto não consegue impedir isso; o aviso de reactor bloqueado
  do `boto run` em development aponta o caso, e o guia diz para preferir
  middlewares sem IO ou com cliente que cede a vez.
- **Compressão e SSE:** o `Rack::Deflater` segura os eventos de um
  `text/event-stream` no buffer. O exemplo do guia usa o `if:` que pula o
  stream.
- **Compressão e segredos (BREACH):** comprimir HTML com segredo e entrada
  refletida vaza o segredo pelo tamanho. O token do `:csrf` já é mascarado
  por request, o que corta esse ataque; o guia avisa sobre outros segredos
  na página.
- **Conexões e fork:** o middleware é construído quando o app é montado. O
  guia avisa que um middleware que abre conexão no `new` deve abri-la na
  primeira chamada, para não compartilhá-la entre os workers do fork.

## Compatibilidade

Só acrescenta, então entra numa versão minor. O `app.middleware` e o
`middleware` do endpoint seguem só com `Boto::Middleware`. No CHANGELOG, em
`Added`: "`plugin.rack` no `config/plugins.rb` liga qualquer middleware Rack
na pilha de plugins, na ordem das linhas e com mescla por ambiente".

## Testes planejados

- `Declarations#rack`: registra a classe, os argumentos, as opções e o
  bloco; `#remove` com a classe.
- Ordem: middleware Rack entre dois plugins globais roda entre eles; vale
  para 404, 405 e preflight.
- Ambientes: o arquivo do ambiente troca os argumentos e mantém a posição;
  classe só do ambiente entra no fim; `remove` tira; classe repetida no
  mesmo arquivo para o boot com arquivo e linha.
- `new` chamado uma vez no boot com o próximo app; o middleware que
  responde sem chamar o app interrompe a cadeia.
- Erro levantado no middleware vira a resposta JSON de erro do projeto.
- Classe que não aceita `new(app)` ou que não responde a `#call` para o
  boot com a mensagem.
- Telemetria: span `plugin` com o nome da classe e só o tempo próprio,
  inclusive com duas fibers ao mesmo tempo.
- Integração com `Rack::Deflater` (resposta com `Content-Encoding: gzip`
  quando o cliente aceita) e com o `if:` que pula o `text/event-stream`.
- Spa com `config/plugins.rb` aceita `plugin.rack`.

## Alternativas descartadas

- **`app.middleware` aceitar middleware Rack:** essa lista roda depois dos
  plugins e tem outra forma (`call_next`); seriam duas formas de middleware
  na mesma lista.
- **`plugin.use` aceitar a classe Rack:** misturaria plugin do Boto e
  middleware Rack no mesmo método; com `rack`, a linha diz o que é.
- **Middleware Rack por endpoint, com `skip`:** antes do roteamento não se
  sabe o endpoint; depois dele, o middleware não vale para 404 e preflight.
- **`Rack::Lint` em volta de cada middleware em development:** custo em todo
  request de development para pegar um erro que o teste do middleware já
  pega.
