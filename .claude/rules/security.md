---
paths:
  - "gems/boto-rb-security/lib/**/*.rb"
  - "gems/boto-rb-redis/lib/**/*.rb"
  - "gems/boto-rb-oauth2/lib/**/*.rb"
  - "gems/boto-rb-oidc/lib/**/*.rb"
  - "gems/boto-rb-web/lib/boto/web/snapshot.rb"
  - "gems/boto-rb-web/lib/boto/web/snapshot/**/*.rb"
  - "gems/boto-rb-web/lib/boto/web/secret_key.rb"
  - "gems/boto-rb-web/lib/boto/web/transports/**/*.rb"
  - "gems/boto-rb/lib/boto/plugin.rb"
  - "gems/boto-rb-storage/lib/boto/storage/signed_url.rb"
  - "gems/boto-rb-storage/lib/boto/storage/file_server.rb"
  - "gems/boto-rb-storage/lib/boto/storage/file_server/**/*.rb"
  - "gems/boto-rb-storage/lib/boto/storage/key.rb"
  - "gems/boto-rb-storage/lib/boto/storage/disk_service.rb"
  - "gems/boto-rb/lib/boto/plugin/**/*.rb"
  - "gems/boto-rb/lib/boto/credentials.rb"
  - "gems/boto-rb/lib/boto/client_ip.rb"
  - "gems/boto-rb/lib/boto/http/app/exit_page.rb"
  - "gems/boto-rb/lib/boto/websocket/**/*.rb"
  - "gems/boto-rb-management-ui/lib/boto/management_ui/password_auth.rb"
  - "gems/boto-rb-management-ui/lib/boto/management_ui/setup.rb"
  - "gems/boto-rb-management-ui/lib/boto/management_ui/monitor/ingest.rb"
  - "gems/boto-rb-management-ui/lib/boto/management_ui/job_request.rb"
  - "gems/boto-rb-management-ui/lib/boto/management_ui/job_request/**/*.rb"
  - "gems/boto-rb-jobs/lib/boto/jobs/panel_actions.rb"
  - "**/config/app.rb"
  - "**/config/plugins.rb"
  - "**/credentials/**"
---

# Plugins de segurança

- Toda proteção é um middleware Rack ligado no projeto (`config/plugins.rb`).
  O endpoint só declara exceções (`skip`) ou exigências (`authenticate`,
  `authorize`, `rate_limit`). A exceção é a origem do WebSocket: o core a
  confere sempre, antes do `:auth`, porque o navegador não aplica CORS a ele.
- Esquema de autenticação novo é uma classe em `Boto::Authentication`:
  `call(env)` lê e valida o protocolo; `authenticate(dado)` é a regra que o
  projeto sobrescreve. Nada de credencial crua fora do esquema.
- Não há ordem fixa no core: os plugins rodam na ordem das linhas, dentro de
  cada grupo. Os globais (`scope :global`: health, hosts, cors,
  secure_headers, sessions, telemetry e os de documentação) rodam antes do
  roteamento; os de endpoint (auth, csrf e rate_limit) rodam depois e aceitam
  `skip`. Uma proteção que precisa
  rodar antes do roteamento (como o CORS, antes do auth) tem de ser global.
- Nunca escreva primitiva de criptografia própria. Use OpenSSL (AES-256-GCM
  para cookies e credentials) e `Rack::Utils.secure_compare` para comparar
  segredos. Quando fizer sentido, reaproveite `rack-protection`.
- A chave vem da `BOTO_SECRET_KEY` ou, sem ela, do `secret_key` das
  credentials (`Boto::Security::SecretKey`, com uma subchave HKDF por uso),
  nunca do código nem de um default embutido.
- Por padrão, a telemetria e os logs mascaram senhas, tokens e
  `Authorization`.
- Opções inválidas falham no boot com mensagem clara, não no primeiro request.
- Os testes cobrem os casos de ataque: sem token, token errado, token
  expirado, `skip` aplicado só ao endpoint certo, `Origin` divergente (csrf) e
  host não permitido (hosts).
- IP do cliente: um plugin ou esquema que precisa dele lê `app.client_ip` no
  `attach(app)` (a regra de `app.trusted_proxies`), nunca monta um
  `Boto::ClientIp` próprio com outra lista.
