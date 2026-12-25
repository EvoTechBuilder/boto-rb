---
name: pull-request
description: Use ao começar a implementar uma feature, correção ou mudança no Boto, antes do primeiro arquivo ou commit, e de novo quando ela estiver pronta para revisão, ou quando pedirem uma branch, um push ou um PR.
---

# Branch e pull request

Toda mudança nasce numa branch própria e chega à `main` por um PR. A exceção é
a skill `release`, que faz o commit da versão e o push direto na `main`.

## 1. Criar a branch

O nome segue os tipos da skill `commit`: `<type>/<description>`, em inglês,
minúsculas, palavras separadas por hífen, sem scope. Exemplos:
`feat/websocket`, `fix/session-expiry`, `docs/oidc-guide`.

1. Rode `git status` e `git branch --show-current`.
2. Se a branch atual já é a desta mudança e o PR dela não foi mesclado nem
   fechado, continue nela. Uma branch com PR mesclado acabou: o que vem
   depois, mesmo sobre o mesmo assunto, nasce numa branch nova.
3. Se há alterações que não são desta mudança, pergunte ao usuário o que fazer
   com elas. Arquivos não rastreados podem ficar onde estão, fora dos commits.
4. Crie sempre a partir da `main` atualizada, nunca de outra branch:

   ```bash
   git fetch origin
   git switch --no-track -c <type>/<description> origin/main
   ```

   Se a mudança depende de uma branch ainda não mesclada, espere o merge dela.
   Se não dá para esperar, pare e avise o usuário.
5. Se a `main` andar enquanto o trabalho está aberto, traga-a com
   `git merge origin/main` e rode de novo os testes afetados. Nada de rebase
   de branch já enviada: ele pede push forçado.

Os commits seguem a skill `commit`.

## 2. Abrir o PR

Usar esta skill já autoriza o push da branch da mudança e a criação do PR.
Não autoriza push na `main`, push forçado nem merge.

1. Rode a suíte completa e o `bundle exec rake rubocop`. Com falha, corrija
   antes; se não der, pare e avise o usuário.
2. Leia `git log origin/main..HEAD` e `git diff origin/main...HEAD`: o PR
   descreve a branch inteira, não só o último commit.
3. Leia `.github/pull_request_template.md` e preencha uma cópia dele num
   arquivo temporário fora do repositório. Se o modelo não existir na branch,
   pare e avise o usuário; não invente outro.
   - Mantenha todas as seções, na ordem do modelo, com o texto em português.
   - Troque cada comentário `<!-- -->` pelo conteúdo. Seção sem conteúdo
     recebe "Não se aplica".
   - Marque `[x]` só no que foi feito e conferido nesta branch. O resto fica
     `[ ]`, com o motivo ao lado quando for um item de Validação ou Checklist.
   - Em Referências, aponte a proposta e o plano em `docs/`.
4. O título segue o formato da skill `commit`, em inglês:
   `feat(boto): add websocket endpoints`. Com breaking change, use `!`.
5. Envie a branch e abra o PR:

   ```bash
   git push -u origin HEAD
   gh pr create --base main --title "<título>" --body-file <arquivo>
   ```

   Se `gh pr view` mostrar que a branch já tem um PR aberto, atualize-o com
   `gh pr edit` em vez de criar outro.
6. Mande o link do PR ao usuário e diga o que ficou sem marcar e por quê. O
   merge é do usuário.
