# 0026 — `boto-rb-scalar`: a UI do Scalar como alternativa ao Swagger UI

Status: **implementada**

Depende da 0012 (`:openapi`) e segue o molde da 0013 (`boto-rb-swaggerui`).

## Problema

- A única UI de documentação do Boto é o Swagger UI (`:swagger_ui`).
- O [Scalar](https://github.com/scalar/scalar) é uma alternativa moderna, com
  busca, exemplos de request em várias linguagens e um cliente HTTP embutido.
- Quem prefere o Scalar hoje precisa servi-lo à mão, de um CDN.

## API pública

```ruby
# Gemfile da solution
gem "boto-rb-scalar"
```

```ruby
# apps/pedidos/config/app.rb
Boto.configure do |app|
  app.use :openapi, auth: false
  app.use :scalar                      # GET /scalar
  app.use :swagger_ui                  # opcional: os dois convivem (GET /docs)
end
```

```ruby
app.use :scalar, path: "/reference"
```

- **`:scalar`:** serve a UI do Scalar em `/scalar` (`path:` muda), apontando
  para o documento do `:openapi`. Os arquivos vêm embutidos na gem, sem CDN.
- **Convivência com o `:swagger_ui`:** são plugins independentes, cada um no
  seu caminho (`/scalar` e `/docs`). Os dois no mesmo caminho dão erro no boot,
  com o nome dos dois.
- **Mesmas regras do `:swagger_ui`:**
  - precisa do `:openapi`; sem ele, o boot falha com a dica;
  - o documento precisa ser público ou protegido por `:basic` (o navegador não
    envia bearer nem API key sozinho), e o boot explica quando não é;
  - um endpoint `GET` no mesmo caminho é erro no boot;
  - respeita o `SCRIPT_NAME`, então funciona atrás do gateway
    (`/catalogo/scalar`);
  - o painel `/_boto` mostra o link do Scalar ao lado do Swagger.
- **Visual:** título do `:openapi`, o rubi do Boto como ícone e a cor de
  destaque do Boto (vermelho rubi) no tema do Scalar.

## Estrutura

```
gems/boto-rb-scalar/                       # gerada com boto plugin new boto-rb-scalar --plugin scalar
├── boto-rb-scalar.gemspec                 # MIT; o Scalar vendorizado também é MIT
├── lib/boto/scalar.rb                     # entrada (Zeitwerk)
├── lib/boto/scalar/version.rb
├── lib/boto/scalar/assets.rb              # lê os arquivos uma vez no boot
├── lib/boto/scalar/page.rb                # HTML sem script inline + initializer.js
├── lib/boto/plugins/scalar.rb             # Boto::Plugins::Scalar
├── lib/tasks/vendor.rake                  # rake vendor:update[versão], só do npm, com integridade
├── assets/boto.css                        # cor de destaque e ajustes do tema
├── assets/ruby.svg
└── vendor/scalar/                         # @scalar/api-reference: standalone.js, LICENSE, VERSION
```

- **Molde da `boto-rb-swaggerui`:** a mesma divisão (plugin, página, assets,
  tarefa de vendor). Onde o código for igual (guarda do `:openapi`, tabela por
  prefixo de `SCRIPT_NAME`, checagem de caminho), copio o padrão; extrair uma
  base comum entre as duas gems fica para quando aparecer uma terceira UI.
- **Core (`boto-rb`):** `:scalar` entra na ordem fixa dos plugins, logo depois
  do `:swagger_ui`.
- **Gateway (`boto-rb-gateway`):** o painel ganha o link do Scalar quando o
  serviço usa o plugin.
- **CI:** a gem entra nas listas de teste e publicação do `ci.yml`. Antes do
  release, o pending trusted publisher da `boto-rb-scalar` precisa ser
  cadastrado.

## Fase do roadmap

Fase 1/2, ao lado da `boto-rb-swaggerui` (documentação da API).

## Performance

- **Boot:** os arquivos do Scalar (cerca de 3 MB) são lidos uma vez e a
  página é montada uma vez por prefixo, como no Swagger UI.
- **Por request:** consulta numa tabela, sem disco nem montagem de HTML. Nada
  muda para quem não usa o plugin.

## Segurança

- **Sem CDN e sem script inline:** a página funciona sob CSP restritiva, e os
  arquivos vêm da gem, com a versão na URL e cache imutável.
- **Vendor verificado:** a tarefa só baixa do registro do npm por https e
  confere a integridade (`dist.integrity`) do pacote.
- **Documento protegido:** a mesma regra do Swagger UI; nada de expor um
  documento protegido por bearer numa página que não consegue autenticar.
- **Cliente HTTP do Scalar:** a UI pode mandar requests para a API a partir do
  navegador do usuário, como o "Try it out" do Swagger. Não envia nada para
  serviços do Scalar: a opção de proxy e telemetria do Scalar fica desligada
  na configuração gerada.

## Compatibilidade

- **Minor, aditiva:** gem nova; o `:swagger_ui` não muda.
- **CHANGELOG:** Added: gem `boto-rb-scalar` com o plugin `:scalar`; o link no
  painel `/_boto`.

## Testes planejados

- **Plugin:** página em `/scalar` e em `path:` customizado; assets com
  `content-type` e cache certos; `HEAD`; métodos não permitidos; sem `:openapi`
  é erro; documento protegido por bearer é erro e por `:basic` passa; endpoint
  no mesmo caminho é erro; `SCRIPT_NAME` nos links.
- **Convivência:** `:scalar` e `:swagger_ui` no mesmo app, cada um no seu
  caminho; os dois no mesmo caminho é erro.
- **Página:** escape do título, URL do documento no initializer, sem script
  inline, proxy e telemetria desligados.
- **Gateway:** link do Scalar no painel e no `services.json`.
- **De ponta a ponta:** solution com `app.use :scalar`, `boto run` e a página
  aberta no navegador carregando o documento.

## Alternativas descartadas

- **Carregar o Scalar de um CDN:** quebra offline e sob CSP restritiva, e põe
  um terceiro no caminho de cada visita à documentação.
- **Uma opção no `:swagger_ui` (`ui: :scalar`):** misturaria duas UIs com
  arquivos e configurações diferentes numa gem só, e quem quer uma carregaria
  as duas.
- **Uma gem genérica de "docs" com várias UIs:** mesmo problema de peso; gems
  separadas deixam cada projeto instalar só o que usa.
- **Substituir o Swagger UI pelo Scalar:** o pedido é ter as duas opções
  funcionando.
