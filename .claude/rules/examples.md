---
paths:
  - "examples/**"
  - ".github/workflows/examples.yml"
---

# Solutions de exemplo (`examples/`)

Cada pasta é uma solution completa feita com o CLI (proposta 0056), rodável
por quem clona e testada na CI (`examples.yml`, um job por exemplo) contra as
gems do repositório (`examples/script/install_gems`).

- **Lacuna do framework:** um exemplo que precisa contornar o Boto não
  contorna. A correção vai na gem, com teste, pela skill `propose-api` quando
  muda API pública (foi assim com a 0065, a 0066, a 0067 e a 0068).
- **Acesso visível:** os exemplos ficam na web, então todo acesso que pede
  login aparece para o usuário: a tela de login lista as contas (de
  `GET /demo`), o README tem a tabela "Access" e o `examples/README.md` a
  coluna "Demo access". As contas de demonstração são públicas de propósito e
  existem só com `BOTO_DEMO=1` (o `store` usa o token `dev-token` de
  development).
- **Segredos:** nunca vão para o git (`master.key`, `.env*` que não sejam
  `.env.example`, credentials decifradas). O `bin/setup` gera os locais
  (`.env.development.local`, modo 0600, sem sobrescrever) com `BOTO_DEMO=1`,
  roda `npm ci` nos spas, as migrations e o seed.
- **README de cada exemplo:** o que ele mostra do Boto, como rodar
  (`bin/setup`, `bin/boto run`, `bin/boto test`), a tabela de acesso
  (incluindo o management-ui em `:3900`) e o smoke. Cada afirmação confere
  com o código.
- **Smoke:** `script/smoke` roda o caminho principal de ponta a ponta (com
  `boto deploy` quando o exemplo mostra produção) e a CI o executa; serviços
  externos (Redis) entram como `services:` do job.
- **Versões:** os Gemfiles e locks citam a versão publicada das gems; a skill
  `release` troca a versão e grava os checksums
  (`examples/script/record_checksums`). Os locks mantêm a plataforma `ruby`.
- **Antes do commit:** `bin/boto test` (com e sem YJIT), `bin/boto check` e,
  num spa, `bin/boto client --check` e `npm run build`.
- **Cliente gerado:** `src/api/<ref>/` e `src/api/boto/` (`telemetry.ts`,
  `events.ts` e `sockets.ts`) nunca são editados à mão. A CI confere o
  cliente com as gems do repositório: uma mudança no gerador pede
  `bin/boto client` nos exemplos com spa (`taskboard` e `helpdesk`).
