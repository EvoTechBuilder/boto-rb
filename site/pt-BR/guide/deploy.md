---
title: Deploy
parent: Guia
lang: pt-BR
permalink: /guide/deploy/
nav_order: 19
---

# Deploy

Esta página explica como cada serviço vira uma imagem Docker e o que acontece dentro dela ao subir.

Cada serviço vira uma imagem Docker só com o próprio código, as libs que ele referencia e as gems deles. O `boto add` de um webapi, spa ou gateway gera o Dockerfile do projeto, que se constrói a partir da raiz da solution:

```bash
docker build -f apps/pedidos/Dockerfile -t pedidos .
docker build -f apps/pedidos/Dockerfile -t pedidos \
  --secret id=bundle_config,src=$HOME/.bundle/config   # com gems privadas
```

O Dockerfile não precisa ser regenerado: refs e gems novas entram no próximo build. Ele é seu, para editar (pacotes do sistema, imagem base). Dentro dele, dois comandos fazem o trabalho:

- **`boto deploy prepare <projeto> --out DIR`**, no estágio de build: copia o projeto e o fecho de refs (sem `test/` e sem `.env*`), escreve um Botofile só com eles e instala as gems desses projetos, em modo deployment.
- **`boto deploy`**, o comando da imagem: sobe o único serviço da solution reduzida com `BOTO_ENV=production`, em `0.0.0.0`, na `PORT` do ambiente, sem reload e com graceful shutdown. Usa um processo por núcleo: o principal carrega o código, abre a porta e faz fork dos workers, que abrem as próprias conexões e atendem na mesma porta. Um worker que morre é substituído.

O mesmo vale fora do Docker, por exemplo para conferir o que vai para a imagem:

```bash
boto deploy prepare pedidos --out ../build/pedidos
cd ../build/pedidos && bundle exec boto deploy
```

- As credenciais de gems privadas entram só no estágio de build, como secret; a imagem final não as carrega e roda com um usuário sem privilégios.
- Em produção as variáveis vêm do ambiente: nenhum `.env` vai para a imagem.
- As credentials criptografadas (`config/credentials.yml.enc`) vão para a imagem; o `config/master.key` não. Passe a chave ao container como `BOTO_MASTER_KEY` (veja [Credentials]({{ '/guide/credentials/' | relative_url }})).
- Migrations não rodam no `boto deploy`: rode `boto db migrate` como etapa do seu pipeline.
- **Arquivos guardados:** o `boto deploy prepare` copia o `config/storage.yml` (é configuração) e nunca a pasta `root` de um serviço `Disk`, como também não copia os arquivos `*.key`. Um `Disk` em produção guarda os arquivos num contêiner só, a não ser que o `root` seja um caminho absoluto num volume montado no servidor. Para vários contêineres, ou para arquivos que precisam sobreviver a um deploy, use `S3` ou `R2` (funcionam em qualquer contêiner): declare a `boto-rb-storage-s3` no Gemfile do projeto, guarde as chaves nas credentials e escreva o `app.storage` do `production`. Veja [Upload de arquivos]({{ '/guide/uploads/' | relative_url }}).
- **Host:** o `boto run` escuta em `127.0.0.1`; `--host` ou `BOTO_HOST` trocam (o dev container usa `BOTO_HOST=0.0.0.0`, para as portas encaminhadas alcançarem o servidor).
- **Processos:** `--processes N` ou `BOTO_PROCESSES=N` fixa o número. `auto`, o padrão, usa a contagem de CPUs, ou a cota de CPU do contêiner quando ela é menor (`cpu.max` no cgroup v2, `cpu.cfs_quota_us` no cgroup v1). Estado em memória fica por worker; o store `:memory` do `:rate_limit`, por exemplo, conta separado em cada um (use o store Redis).
- **Jobs:** com o `:jobs`, o `boto deploy` também sobe um processo para os jobs no mesmo contêiner, e o `SIGTERM` deixa os que estão rodando terminarem ou voltarem para a fila. Cada réplica da API roda jobs. Veja [Jobs]({{ '/guide/jobs/' | relative_url }}).

O [exemplo store](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/store) usa o mesmo Dockerfile na API `sales`, como no capítulo 11 do tutorial.

## Checklist de produção

O Boto atende HTTP sozinho, mas o ingress na frente dele ainda tem um papel. Esta lista diz o que o ingress precisa fazer, e as opções que o Boto precisa para casar com ele.

- **TLS:** o ingress termina o TLS e redireciona `http` para `https`. O Boto não tem `force_ssl`: o redirect fica no ingress.
- **Headers de proxy:** o ingress manda `X-Forwarded-Proto` e `X-Forwarded-For`, e sobrescreve qualquer valor que o cliente tenha mandado. O Boto só lê o `X-Forwarded-For` quando o peer direto está em `app.trusted_proxies`, então liste a rede do ingress:

```ruby
# apps/pedidos/config/app.rb
Boto.configure do |app|
  app.trusted_proxies %w[10.42.0.0/16]
end
```
{: data-file="apps/pedidos/config/app.rb" }

  Sem essa declaração, as redes privadas são os proxies confiáveis. Todo IP de cliente que o projeto lê (`:rate_limit`, SSE, `:telemetry`, o throttle do `Basic`) segue essa regra, a não ser que o plugin tenha o seu `trusted_proxies:`.
- **Timeouts:** o servidor do Boto corta a conexão que fica sem mandar bytes por mais tempo que o timeout de IO, 30 segundos por padrão. Vale para os headers, o corpo e um keep-alive ocioso. Troque com `boto deploy --io-timeout 30` ou `BOTO_IO_TIMEOUT=30`, e deixe o `heartbeat` do SSE abaixo dele, ou o boot recusa. O timeout não limita o tempo total dos headers: um cliente que manda um byte a cada 29 segundos não é cortado. Os limites totais (headers, corpo, resposta) ficam no ingress.
- **Limites:** a quantidade de headers e as conexões por IP ficam com o ingress. O Boto não os conta.
- **Store do rate limit:** o store `:memory` conta por processo e zera no restart. Em produção, compartilhe a contagem com o Redis:

```ruby
# apps/pedidos/config/plugins.rb
plugin.use :rate_limit, limit: 300, period: 60,
           store: Boto::Redis::RateLimitStore.new(url: -> { plugin.env.fetch("REDIS_URL") })
```
{: data-file="apps/pedidos/config/plugins.rb" }

  O `boto check` avisa sobre o store em memória em produção.
- **Sessões:** dê validade a toda sessão. `expire_after:` é o tempo parado, e `max_age:` é o máximo que a sessão vive desde o login, com ou sem visitas:

```ruby
# apps/painel/config/plugins.rb
plugin.use :sessions, expire_after: 2 * 3600, max_age: 12 * 3600
```
{: data-file="apps/painel/config/plugins.rb" }

  O `boto check` avisa sobre um `:sessions` sem nenhuma das duas opções.
- **Processos:** o `auto` respeita a cota de CPU do contêiner, então o padrão serve num contêiner com limite. Fixe `BOTO_PROCESSES` só se quiser outro número.
- **Readiness:** o `/health/ready` roda os checks, então mostra qual dependência falhou. Deixe o orquestrador chamá-lo na rede interna, e não o publique na internet. O `/health/live` não roda checks.
- **Chave secreta:** o `BOTO_SECRET_KEY` é obrigatório fora do `development`. Gere com `openssl rand -hex 32` (64 caracteres hexadecimais, 32 bytes) e guarde no cofre de segredos da plataforma. As sessões são cifradas com uma chave derivada dele, então trocá-lo desloga todo mundo.
