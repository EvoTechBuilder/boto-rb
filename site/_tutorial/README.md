# Tutorial da loja: execução real dos capítulos 1 a 12 (rodada 2)

Esta pasta guarda a execução real dos capítulos do tutorial (proposta 0045,
"Getting started"), com a solution `store`, a webapi `sales`, a library
`catalog`, a operation `place_order`, o spa `storefront` e o `gateway`. Os
capítulos 7 a 11 foram rodados sobre a solution dos capítulos 1 a 6, com as gems
do repositório reinstaladas num `GEM_HOME` isolado. O `replay.sh` refez a rodada
inteira (1 a 12) do zero, do mesmo jeito. O capítulo 12 (`web`, com views e
componentes) usa a gem `boto-rb-web`, que também entra no `GEM_HOME` isolado.

As pastas `01-` a `06-` ainda não estão aqui: a saída dos capítulos 1 a 6 fica em
`$WORK/logs` e a cópia para estas pastas é da task 5a.

## O que tem aqui

- `NN-capitulo/output.txt`: cada comando executado (`$ comando`), a saída real e
  `# exit N`. Os `curl` aparecem com o status HTTP e o corpo. Os comandos que
  falharam ficam no arquivo, de propósito.
- `NN-capitulo/...`: os arquivos que o capítulo cria ou muda, no caminho relativo
  à solution (a diferença entre dois snapshots). Sem `node_modules`, `dist`,
  bancos SQLite, logs e o `tsconfig.tsbuildinfo` (cache do `tsc -b`).
- `11-deploy/`: a pasta que `boto deploy prepare sales` gera, sem `vendor/` (as
  gems instaladas) e sem os bancos.
- `replay.sh`: a sequência completa de comandos, na ordem em que rodou. Ele
  apaga a solution anterior e refaz os onze capítulos. No fim, sanitiza os logs:
  o caminho da pasta de trabalho vira `$WORK`, o do repositório vira
  `$BOTO_REPO` e o dono de `ls -l` vira `user`. No capítulo 12, a chave
  `BOTO_SECRET_KEY` vira `<valor>`, o token CSRF `<token>` e o cookie da sessão
  `<cookie>`.
- `rec.sh` e `env.sh.example`: auxiliares do `replay.sh`.

## Como repetir

O tutorial roda com as gems construídas a partir de `gems/*` do repositório, num
`GEM_HOME` isolado (fora do repositório). Passos (a pasta `WORK` é uma pasta de
trabalho fora do repositório):

```bash
WORK=/caminho/fora/do/repo/tutorial/rodada2
mkdir -p "$WORK/gemhome" "$WORK/gems"
cp site/_tutorial/env.sh.example "$WORK/env.sh"   # ajuste o WORK dentro dele
cp site/_tutorial/rec.sh "$WORK/rec.sh"
. "$WORK/env.sh"

cd /caminho/do/repo/gems
for g in boto-rb boto-rb-*; do
  (cd "$g" && gem build "$g.gemspec" -o "$WORK/gems/$g.gem")
done

cd "$WORK/gems"
for g in boto-rb boto-rb-data boto-rb-security boto-rb-redis boto-rb-swaggerui \
         boto-rb-scalar boto-rb-telemetry boto-rb-management-ui boto-rb-gateway boto-rb-web boto-rb-cli; do
  gem install --no-document "$g.gem"
done

WORK="$WORK" BOTO_REPO=/caminho/do/repo sh /caminho/do/repo/site/_tutorial/replay.sh
```

Observações:

- `replay.sh` usa o `boto` do repositório (`ruby -I.../gems/boto-rb-cli/lib
  .../exe/boto`) só para o `boto new`. Depois, roda o `bin/boto` da solution, que
  usa as gems instaladas no `GEM_HOME`. Como o leitor vai usar a gem publicada,
  os comandos são os mesmos: troque o `ruby -I... exe/boto new` por `boto new`.
- `bin/setup` (capítulo 2) e `bin/boto bundle` baixam do rubygems as gems de
  terceiros. As `boto-rb*` vêm do `GEM_HOME` local.
- `npm install` (capítulo 9) precisa de rede.
- O capítulo 11 precisa do Docker rodando. O `replay.sh` cria a imagem
  `store-sales-tutorial`; ela fica no Docker até você rodar
  `docker image rm store-sales-tutorial`.
- `bin/dev` roda em segundo plano só durante os `curl` (capítulos 3, 5, 6, 8 e
  10) e é encerrado em seguida. A porta 3000 foi conferida livre depois de cada
  uso.
- Os nomes das migrations (`2026120319xxxx_...`) mudam a cada execução.
- O replay inteiro levou menos de 10 minutos nesta máquina, com a imagem Docker
  em cache de uma execução anterior.

## Comandos de cada capítulo

```text
01  ruby -v; gem list boto-rb-cli; boto --version; boto help
02  boto help new; boto new store; cd store; cat Botofile; bin/setup; cat Gemfile.projects; ls -la
03  bin/boto help add; bin/boto add webapi sales; bin/boto bundle; cat Botofile;
    cat Gemfile.projects; cat apps/sales/config/plugins.rb; cat apps/sales/config/database.yml;
    bin/dev --help; bin/dev & + curl /health/live, /openapi.json, /  (depois kill)
04  bin/boto add library catalog; bin/boto g model catalog product "name:string{120}" "price:decimal{10,2}";
    bin/boto ref sales catalog; bin/boto bundle; bin/boto g repository sales product --model catalog/product;
    bin/boto g migration sales create_products "name:string{120}" "price:decimal{10,2}";
    bin/boto db status | migrate | status; cat dos arquivos gerados;
    bin/boto g model sales order "product:references" "quantity:integer"; cat src/models/order.rb e a migration;
    bin/boto db migrate; db status; bin/boto check; bin/boto test sales (falha: testes gerados com flunk);
    escrita manual dos testes de repository; bin/boto test sales; bin/boto test catalog;
    cd apps/sales && boto test (o boto de dentro da pasta do projeto);
    libs/catalog/src/models/leak.rb temporário; bin/boto check (falha); rm leak.rb; bin/boto check
05  bin/boto help generate; bin/boto g endpoint sales products index (falha: nome);
    bin/boto g endpoint sales products/index|show|create; cat dos endpoints; bin/boto test sales (500: NotImplementedError);
    bin/boto g schema sales product_input ...; bin/boto g schema sales product ...;
    bin/boto g endpoint sales products/index|show|create --force;
    escrita manual dos corpos e dos testes; bin/dev & + curl (products) + kill;
    bin/boto test sales; bin/boto test catalog; bin/boto check
06  bin/boto g operation sales place_order; bin/boto g schema sales order_input ...;
    bin/boto g schema sales order ...; bin/boto g endpoint sales orders/create;
    bin/boto test sales (falha: flunk e NotImplementedError);
    escrita manual da operation, do endpoint e dos testes; bin/boto test sales;
    bin/dev & + 3 curl (POST /orders) + kill; bin/boto test; bin/boto check;
    RUBY_YJIT_ENABLE=1 bin/boto test; env -u RUBY_YJIT_ENABLE bin/boto test
07  bin/boto help test; bin/boto test sales (28 runs); escrita de show_call_test.rb (chama Show.new.call);
    bin/boto test sales (30 runs); bin/boto test; RUBY_YJIT_ENABLE=1 bin/boto test; env -u RUBY_YJIT_ENABLE bin/boto test
08  cat plugins.rb (solution, development, test) e index.rb; bin/dev & + curl (/health/live, /products/1 sem token,
    com dev-token, com token errado, POST /orders sem token, /products sem token);
    escrita de index.rb com skip :auth; bin/dev reload; curl /products (200) e /products/1 (401); kill;
    lsof da porta 3000; escrita de index_auth_test.rb e create_auth_test.rb; bin/boto test sales; bin/boto check
09  bin/boto help add; bin/boto add spa storefront --refs sales; bin/boto bundle; cat Botofile;
    cat Gemfile.projects; cat apps/storefront/config/plugins.rb; cat apps/storefront/package.json;
    npm install (em apps/storefront); bin/boto client; bin/boto client --check;
    escrita de App.tsx (lista produtos com sales.productsIndex()); npm run build (passa);
    escrita do schema com name renomeado para title; bin/boto client; grep no types.ts;
    npm run build (falha: TS2339 em App.tsx); volta o schema ao name; bin/boto client;
    bin/boto client --check; npm run build (passa)
10  bin/boto help add; bin/boto templates install boto-rb-gateway; bin/boto bundle; bin/boto templates list;
    bin/boto add gateway gateway --refs sales,storefront; cat apps/gateway/Gemfile; bin/boto bundle;
    cat Botofile, Gemfile.projects, plugins.rb; gem "boto-rb-management-ui" no Gemfile da raiz; cat Gemfile;
    bin/boto bundle; bin/boto check (3 rodadas, solution inteira);
    bin/dev & + curl / (gateway), /sales/products, /sales/products/1 com token, /storefront/,
    /storefront/_boto/telemetry.json, :3900/ e :3900/services.json (management UI) + kill; lsof
11  bin/boto help deploy; bin/boto deploy prepare sales --out $WORK/deploy/sales; ls -l; find; cat Botofile,
    Gemfile.projects, .bundle/config; find ... -name "*.sqlite3" | wc -l (0); docker info;
    docker build -f apps/sales/Dockerfile -t store-sales-tutorial .; docker image ls store-sales-tutorial
```

## Resultado

Capítulos 1 a 6 (rodada anterior, refeita pelo replay):

- `bin/boto test` (catalog e sales) passa no fim do capítulo 6, com e sem
  `RUBY_YJIT_ENABLE=1`: 2 projetos, 0 falhas (`catalog`: 5 runs; `sales`: 28 runs).
- `bin/boto check`: sem violação de isolamento.
- O `order` com `product:references` (capítulo 4) gera `belongs_to :product,
  model: "Catalog::Product"` e a migration com `t.references :product`, que cria
  a chave estrangeira. O `bin/boto check` continua limpo, e o boot de `sales`
  passa.

Capítulos 7 a 11:

- **07 Testing:** `bin/boto test sales` passa com 28 runs; com o `show_call_test.rb`
  (dois testes que chamam `Sales::Products::Show.new.call` direto, um para
  produto existente e um que levanta `Boto::Error::NotFound`), 30 runs, 42
  assertions, 0 falhas. `bin/boto test` (catalog 5 runs, sales 30 runs) passa
  com e sem YJIT.
- **08 Authentication:** sem token, `GET /products/1` responde 401
  (`www-authenticate: Bearer realm="Boto"`, corpo
  `{"type":"about:blank","title":"Unauthorized","status":401}`); com
  `Authorization: Bearer dev-token`, 200; com token errado, 401; `POST /orders`
  sem token, 401. Depois de `skip :auth` em `Sales::Products::Index`, `GET
  /products` sem token responde 200 (o reload de desenvolvimento pegou a
  mudança, sem reiniciar), e `/products/1` continua 401 sem token. Testes:
  32 runs, 0 falhas (dois novos: `index_auth_test.rb` e `create_auth_test.rb`).
  `bin/boto check` sem violação.
- **09 Frontend:** `bin/boto add spa storefront --refs sales` cria o spa, o
  cliente `src/api/sales/` e o agente `src/api/boto/`; `bin/boto bundle` acrescenta
  `boto-rb-telemetry` ao `Gemfile.projects`; `npm install` instala 69 pacotes;
  `bin/boto client --check` diz "Client up to date". O `App.tsx` lista os produtos
  com `sales.productsIndex()`, e o `npm run build` (`tsc -b && vite build`) passa,
  exit 0. Mudança de contrato: `name` vira `title` no `ProductSchema`, `bin/boto
  client` regenera o cliente, e o `npm run build` falha com `src/App.tsx(18,22):
  error TS2339: Property 'name' does not exist on type 'ProductSchema'` (exit 1).
  Volta ao `name`, `bin/boto client` e `client --check` ("Client up to date"), e o
  build passa de novo (exit 0).
- **10 Gateway:** `bin/boto templates install boto-rb-gateway` (escreve a gem no
  `Gemfile` da solution), `bin/boto bundle` e `bin/boto add gateway gateway --refs
  sales,storefront` (exit 0, sem editar o `Gemfile` do projeto). O `Gemfile` do
  gateway fica só com `boto-rb-security`, `boto-rb-data` e `sqlite3`. `bin/boto
  check` da solution inteira passa nas 3 rodadas ("No isolation violations in 4
  projects", com o aviso de telemetria). `bin/dev` sobe a solution inteira e o
  gateway responde na porta 3000: `GET /` devolve `{"status":"up","panel":"http://127.0.0.1:3000/_boto"}`;
  `GET /sales/products` sem token devolve 200 (endpoint público); `GET
  /sales/products/1` com `dev-token` devolve 200; `GET /storefront/` devolve o HTML
  do Vite com a `<meta name="boto-telemetry">`. Depois do `kill`, a porta 3000
  ficou livre e nenhum processo ruby ou node escutava.
- **11 Deploy:** `bin/boto deploy prepare sales --out ...` gera a pasta com
  `Botofile` reduzido (só `sales` e `catalog`), `Gemfile`, `Gemfile.lock`,
  `Gemfile.projects`, `.bundle/config` (`BUNDLE_WITHOUT` com os grupos de
  desenvolvimento, teste, storefront e gateway), `apps/sales/` e `libs/catalog/`,
  e o `vendor/bundle` com as 40 gems instaladas. Nenhum `.sqlite3` vai para a pasta
  (`find ... -name "*.sqlite3" | wc -l` dá 0). `storefront` e `gateway` ficam de
  fora ("skipped"). `docker build -f apps/sales/Dockerfile -t store-sales-tutorial
  .` (raiz da solution) passa, exit 0; a imagem tem 343 MB em disco. O Docker está
  disponível nesta máquina (`docker info`).

## Problemas encontrados

Os problemas que o framework tinha nesta rodada foram corrigidos no próprio Boto
e os passos já refletem a correção:

- `bin/boto check` (solution inteira) falhava de forma intermitente com
  `SchemaMismatch` (commit d2f025e: o reload da library entre os boots do `check`).
- `bin/boto add gateway` recusava a gem `boto-rb-gateway` que a solution já
  declarava no Gemfile da raiz (commit 8bd3e0e). Agora o `add` não escreve essa
  gem no Gemfile do projeto, e o capítulo 10 não edita o Gemfile à mão.
- `bin/boto deploy prepare` copiava `db/*.sqlite3` locais para a pasta de
  `--out` (commit a201aa4). O capítulo 11 agora não tem nenhum `.sqlite3`.
- A demonstração de contrato do capítulo 9 (proposta 0045) estava faltando. Agora
  o `App.tsx` usa o cliente gerado e a renomeação quebra o build.

Pontos que continuam abertos:

1. **Fluxo do gateway (passo do tutorial, não é bug).** `boto add gateway` só
   acha o template se a gem `boto-rb-gateway` estiver no bundle da solution. Por
   isso o capítulo 10 faz `bin/boto templates install boto-rb-gateway`, `bin/boto
   bundle` e só depois `bin/boto add gateway`. Sem esse passo, o `add` falha com
   `boto: unknown template "gateway" (...; is its gem in the Gemfile?)`, exit 1.
   O `README` de `boto-rb-gateway` diz que o `add` escreve a gem no `Gemfile` do
   projeto; com a gem na solution, ele não escreve.
2. **Aviso esperado no `check`:** `storefront: uses :telemetry but production has
   no BOTO_MONITOR_URL, so it collects nothing`. O tutorial não define a variável
   de produção; o aviso aparece em todo `check` da solution com o spa.
3. **`Gemfile.projects` da pasta de deploy não é reduzido.** Ele ainda lista as
   gems dos grupos que o deploy não instala (`boto-rb-telemetry` do storefront e
   os grupos do gateway). O bundle avisa `Gems in the groups ... were not
   installed` e não as instala. Cosmético.
4. **A imagem usa as gems publicadas.** O `bundle install` do Dockerfile baixa
   `boto-rb*` 0.31.0 do rubygems (`Fetching boto-rb 0.31.0`), não as gems deste
   checkout. Mudanças locais no core não aparecem na imagem.
5. **`npm install` (capítulo 9):** `npm audit` reporta 1 vulnerabilidade de
   severidade alta, e o npm avisa que o script do `esbuild` não está aprovado. Não
   mexi nas dependências.
6. **Vite no encerramento:** ao dar `kill` no `bin/dev`, o Vite imprime `[vite]
   Pre-transform error: The service is no longer running`. É só ruído do
   encerramento, depois do último `curl`.
7. **Dono de `ls -l`.** O dono é o usuário local, no grupo `wheel` nesta máquina. Troquei
   só o dono por `user` e mantive `wheel`, em vez de escrever `staff`, para não
   inventar o grupo da saída.
