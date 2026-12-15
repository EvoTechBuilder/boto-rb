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
- **Processos:** `--processes N` ou `BOTO_PROCESSES=N` fixa o número (`auto`, o padrão, usa a contagem de CPUs). Num container com limite de CPU o `auto` pode contar mais núcleos do que a cota: fixe `BOTO_PROCESSES` no Kubernetes. Estado em memória fica por worker; o store `:memory` do `:rate_limit`, por exemplo, conta separado em cada um (use o store Redis).

O [exemplo store](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/store) usa o mesmo Dockerfile na API `sales`, como no capítulo 11 do tutorial.
