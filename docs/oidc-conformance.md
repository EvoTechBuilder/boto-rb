# Roteiro: OpenID Conformance Suite contra o Boto

Status: **executado em 2026-12-19** com a suíte 5.3.5: Basic RP, Config RP
e Form Post RP passam. O relatório
[`docs/oidc-conformance/2026-12-19.md`](oidc-conformance/2026-12-19.md)
traz o resultado por módulo, os defeitos achados e o driver usado, que
dispensa o app `web` abaixo (o caminho deste roteiro, pelo app, ainda não
foi feito). O roteiro faz parte da proposta 0077 e fica fora da CI, como o
benchmark do ORM: a suíte precisa de um contêiner e de rede.

A imagem pronta da suíte sobe com o `docker-compose-prebuilt.yml` do
repositório dela, em `https://localhost.emobix.co.uk:8443` (o nome resolve
para `127.0.0.1`).

## O que se testa

A [OpenID Conformance Suite](https://gitlab.com/openid/conformance-suite) é a
suíte de certificação da OpenID Foundation. Nos testes de Relying Party (RP),
ela faz o papel do provedor (o *OP*) e o app do Boto é o RP em teste.

Três planos cobrem o que o Boto faz (proposta 0077, Fora de escopo):

- **Basic RP**: o fluxo de código (`response_type=code`).
- **Config RP**: discovery e rotação de chaves.
- **Form Post RP**: `response_mode: :form_post`.

Implicit RP e Hybrid RP ficam de fora: o Boto segue só com o fluxo de código.

Os nomes dos testes vêm do plano de teste dentro da própria suíte. Este
roteiro não os lista, porque eles mudam entre versões da suíte.

## O que o app precisa

- Um projeto `web` (`boto add web painel`), com `:sessions` e `:csrf`
  declarados antes de `:oidc`, como no guia de OpenID Connect.
- Um provedor `:oidc` no `config/plugins.rb`. O `issuer` é o que a suíte
  informa no plano; o `client_id`, o `client_secret` e o `redirect_uri` são os
  que a suíte gera ou pede para o plano. Segredos ficam nas credentials
  (`boto credentials edit painel`), não no código.
- Os endpoints de login gerados por `boto g oidc-login painel suite`
  (`Sessions::Start`, `Sessions::Callback` e `Sessions::Destroy`, com testes).
  O callback gerado já aceita `code` opcional e `error`, e trata o
  `InteractionRequired` do `prompt=none`.
- Para o plano Form Post RP, o callback precisa ser um `POST` com corpo de
  formulário, como no exemplo do Apple no guia. O callback gerado é um `GET`.
- O app precisa ser alcançável pela suíte no endereço que o plano usa. Em
  development, `boto run` escuta em `127.0.0.1`; `--host` ou `BOTO_HOST`
  mudam isso. Confirme no plano qual endereço e qual porta a suíte usa.

## Passos

1. Criar a solution e o projeto de teste:

   ```sh
   boto new conformance
   cd conformance
   boto add web painel
   ```

2. Gerar o login do provedor `suite`:

   ```sh
   boto g oidc-login painel suite
   ```

3. Declarar o provedor `suite` no `apps/painel/config/plugins.rb`, com o
   `issuer` que a suíte dá no plano, e as credentials do provedor.

4. Juntar os Gemfiles e conferir o projeto:

   ```sh
   boto bundle
   boto check painel
   ```

   Os avisos do `boto check` sobre opções que enfraquecem o login devem ser
   zero para o plano, ou justificados no relatório.

5. Subir o app, em um endereço que a suíte alcance:

   ```sh
   boto run painel --host 0.0.0.0
   ```

6. Obter a suíte no GitLab da OpenID Foundation e subi-la em contêiner com o
   `docker compose` do próprio projeto. O arquivo e a porta da interface estão
   no README do projeto, na versão que você for usar. Não copie os comandos
   daqui sem conferir.

7. Na suíte, criar um plano de **Basic RP**. Preencher a URL do app, o
   `redirect_uri` e os dados de cliente que o plano gera. Colocar esses dados
   nas credentials e reiniciar o `boto run`.

8. Seguir os passos do plano: a suíte diz qual URL de login abrir no navegador
   e confere a resposta do app. Corrigir o que falhar, rodar de novo e anotar
   a causa de cada falha.

9. Repetir os passos 7 e 8 para **Config RP** e **Form Post RP**. O plano
   Form Post só passa com o callback em `POST` (veja "O que o app precisa").

10. Exportar o resultado de cada plano pela suíte, no formato que ela oferece
    na versão usada, e passar o conteúdo para o relatório.

## Onde guardar o relatório

Um arquivo por execução, em `docs/oidc-conformance/<AAAA-MM-DD>.md` (por
exemplo, `docs/oidc-conformance/2026-12-19.md`). O arquivo traz:

- a data da execução, a versão ou o commit da suíte e a versão de
  `boto-rb-oidc` e `boto-rb-oauth2` usada;
- os planos executados (Basic RP, Config RP, Form Post RP);
- uma tabela com um teste por linha: o nome como aparece no plano, o resultado
  (passou, falhou, avisou ou não se aplica) e a observação;
- para cada falha, a causa e o que foi feito (correção, ou a justificativa de
  não corrigir).

Os nomes na tabela vêm da suíte, nunca de uma cópia deste roteiro.
