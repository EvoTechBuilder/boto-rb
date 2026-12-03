# Tutorial da loja: execução real dos capítulos 1 a 6 (rodada 2)

Esta pasta guarda a execução real dos capítulos 1 a 6 do tutorial (proposta
0045, "Getting started"), com a solution `store`, a webapi `sales`, a library
`catalog` e a operation `place_order`. Foi rodada de novo do zero, com as gems
do repositório que já trazem as correções de `boto-rb-data` (commit 80b91e5) e
`boto-rb-cli` (commit 991342e) para o `references` entre projetos.

## O que tem aqui

- `NN-capitulo/output.txt`: cada comando executado (`$ comando`), a saída real e
  `# exit N`. Os `curl` aparecem com o status HTTP e o corpo. Os comandos que
  falharam ficam no arquivo, de propósito.
- `NN-capitulo/...`: os arquivos que o capítulo cria ou muda, no caminho relativo
  à solution. No capítulo 2 vêm todos os arquivos do `boto new` e do `bin/setup`;
  nos capítulos 3 a 6, só o que cada um criou ou alterou (pela diferença entre um
  snapshot e o seguinte).
- `replay.sh`: a sequência completa de comandos, na ordem em que rodou. Ele
  apaga a solution anterior e refaz os seis capítulos.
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
cp site/_tutorial/replay.sh "$WORK/replay.sh"     # ajuste o WORK dentro dele
. "$WORK/env.sh"

cd /caminho/do/repo/gems
for g in boto-rb boto-rb-*; do
  (cd "$g" && gem build "$g.gemspec" -o "$WORK/gems/$g.gem")
done

cd "$WORK/gems"
for g in boto-rb boto-rb-data boto-rb-security boto-rb-redis boto-rb-swaggerui \
         boto-rb-scalar boto-rb-telemetry boto-rb-gateway boto-rb-cli; do
  gem install --no-document "$g.gem"
done

sh "$WORK/replay.sh"
```

Observações:

- `replay.sh` usa o `boto` do repositório (`ruby -I.../gems/boto-rb-cli/lib
  .../exe/boto`) só para o `boto new`. Depois, roda o `bin/boto` da solution, que
  usa as gems instaladas no `GEM_HOME`. Como o leitor vai usar a gem publicada,
  os comandos são os mesmos: troque o `ruby -I... exe/boto new` por `boto new`.
- `bin/setup` (capítulo 2) chama `bundle install`, que baixa do rubygems as gems
  de terceiros. As `boto-rb*` vêm do `GEM_HOME` local.
- `bin/dev` roda em segundo plano só durante os `curl` (capítulos 3, 5 e 6) e é
  encerrado em seguida. A porta 3000 foi conferida livre depois de cada uso.
- Os nomes das migrations (`2026120319xxxx_...`) mudam a cada execução.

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
    bin/boto g model sales order "product:references" "quantity:integer"; cat models/order.rb e a migration;
    bin/boto db migrate; db status; bin/boto check; bin/boto test sales (falha: testes gerados com flunk);
    escrita manual dos testes de repository; bin/boto test sales; bin/boto test catalog;
    libs/catalog/models/leak.rb temporário; bin/boto check (falha); rm leak.rb; bin/boto check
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
```

## Resultado

- `bin/boto test` (catalog e sales) passa no fim do capítulo 6, com e sem
  `RUBY_YJIT_ENABLE=1`: 2 projetos, 0 falhas (`catalog`: 5 runs; `sales`: 28 runs).
- `bin/boto check`: sem violação de isolamento.
- O `order` com `product:references` (capítulo 4) gera `belongs_to :product,
  model: "Catalog::Product"` e a migration com `t.references :product`, que cria
  a chave estrangeira. O `bin/boto check` continua limpo, e o boot de `sales`
  passa.
- A operation `place_order` e o endpoint `orders/create` ficaram como estavam
  (sem `includes: :product`).

## Lacunas e diferenças em relação ao texto da proposta 0045

Cada item abaixo veio de um comando real (o `output.txt` indicado tem a saída).

1. **Testes gerados com `flunk`.** Repository, endpoint, schema e operation
   saem com `flunk`, e o `bin/boto test` falha até o leitor escrever o corpo.
   Os corpos deste tutorial foram escritos à mão, e cada arquivo está nos
   capítulos.
2. **Endpoint gerado com `NotImplementedError`.** O `call` sai levantando
   `NotImplementedError` (500 no curl). O `--force` depois de criar os schemas é
   o que liga `body` e `returns` (sem eles, o gerador escreve `skip --returns ...`).
3. **Nome do endpoint:** `boto g endpoint sales products index` falha (`Usage`);
   o formato é `products/index` (o próprio `boto help generate` mostra
   `boto g endpoint catalogo products/show`).
4. **POST devolve 200**, não 201 (`05-endpoints-and-schemas/output.txt`). O texto
   do tutorial deve dizer 200.
5. **Preço sai `19.9`**, e não `19.90`, nas respostas JSON (BigDecimal).
6. **`GET /` na `sales` devolve 404** (problem+json). A proposta 0045, capítulo 3,
   cita `GET /`. Pelo CLAUDE.md do repositório, quem responde `GET /` com
   `{"status":"up",...}` é o gateway, que este tutorial ainda não tem.
7. **`:auth` já vem no `config/plugins.rb` do template webapi.** O token de
   development é `dev-token`; por isso os `curl` dos capítulos 5 e 6 usam
   `Authorization: Bearer dev-token`. Não testei a resposta sem o header. O
   capítulo 8 vai encontrar o `:auth` pronto.
8. **Saída do `boto new`:** a última linha diz `Next: cd store && boto add webapi api`,
   com o nome `api`, e não `sales`. O `boto new` também cria `AGENTS.md`, que a
   proposta não cita.
9. **Saída do `bin/dev` em arquivo:** o `Boto running` aparece no log do
   processo (copiado para cada `output.txt`). Não medi se a linha sai antes do
   encerramento; só conferi que ela está no arquivo depois de parar o servidor.

Fora do `replay.sh`, numa exploração anterior (mesma versão), `boto db rollback`
sem o nome do projeto deu `Usage` (exit 1), embora o `boto help db` mostre
`[project]` como opcional. Não entrou no tutorial.
