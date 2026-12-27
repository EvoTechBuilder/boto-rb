# 0084: `ui-select`, o select do kit de UI

Status: aprovada (2026-12-27). Plano: [2026-12-27-ui-select](../plans/2026-12-27-ui-select.md).

## Problema

O `ui-input` num `<select>` estiliza só a caixa fechada. A lista aberta é a do
sistema: não segue os tokens, o tema escuro nem os cantos, e muda de um
navegador para outro. O
[Select do shadcn/ui](https://ui.shadcn.com/docs/components/base/select) mostra
a mesma lista em todo lugar, com grupos, separador, item desabilitado, rolagem
e estado de erro.

## API pública

### No formulário

```erb
<div class="ui-field">
  <%= f.label :category, "Categoria" %>
  <%= f.select :category, CATEGORIES, prompt: "Escolha", as: "ui-select" %>
  <%= f.error :category %>
</div>
```

O `as:` já existe (proposta 0069). As opções podem ser uma constante ou uma
lista de um state (`f.select :dish_id, dishes, value: :id, label: :name`), como
hoje.

### Escrito à mão

O `<ui-select>` envolve um `<select>` comum:

```erb
<label for="category">Categoria</label>
<ui-select>
  <select id="category" [(model)]="category">
    <option value="">Escolha</option>
    <optgroup label="Frutas">
      <option value="apple">Maçã</option>
      <option value="grape" disabled>Uva</option>
    </optgroup>
    <hr>
    <optgroup label="Legumes">
      <option value="carrot">Cenoura</option>
    </optgroup>
  </select>
</ui-select>
```

O componente não tem `prop` nem `model`: tudo se escreve no `<select>`, com os
nomes do HTML.

### Grupos no `f.select`

Um Hash de Hashes vira grupos, no `f.select` nativo e no `ui-select`:

```ruby
CATEGORIES = {
  "Frutas" => { "apple" => "Maçã", "grape" => "Uva" },
  "Legumes" => { "carrot" => "Cenoura" }
}.freeze
```

Hoje esse Hash escreve o Hash de dentro como texto da opção, então nenhum uso
correto muda.

### De onde vem cada parte

| No shadcn | No Boto |
| --- | --- |
| `Select`, `SelectTrigger`, `SelectContent` | `<ui-select>` em volta do `<select>` |
| `SelectItem` | `<option>` |
| `SelectGroup` e `SelectLabel` | `<optgroup label="...">` |
| `SelectSeparator` | `<hr>` |
| `placeholder` | `prompt:`, ou uma primeira `<option value="">` |
| `disabled` | `disabled` no `<select>`, na `<option>` ou no `<optgroup>` |
| `aria-invalid` | o `f.select` já escreve |

## Como funciona

O `<select>` nativo continua na página como fonte da verdade: das opções, do
valor e do formulário. Um hook desenha por cima um botão e uma lista, e leva a
escolha de volta para ele.

- **`[(model)]`, `required`, `name`, o 422 e o foco no primeiro campo
  inválido** continuam no `<select>` da view. Nada disso é refeito.
- **As opções não entram no snapshot** do componente.
- **O hook desenha dentro do próprio elemento**, que o redesenho da página não
  toca. Um `MutationObserver` no `<select>` refaz a lista quando a view muda as
  opções, o valor ou os `aria-*`.
- **A lista é um `popover`**, então fica por cima de tudo, inclusive dentro do
  `ui-dialog`, e fecha com Esc ou com um clique fora.
- **Antes de o JavaScript carregar**, aparece o `<select>` nativo, que funciona.

### Teclado e leitor de tela

Segue o padrão
[select-only combobox](https://www.w3.org/WAI/ARIA/apg/patterns/combobox/examples/combobox-select-only/)
da W3C: `role="combobox"` no botão e `role="listbox"` na lista, com o nome do
`<label>`.

| Tecla | O que faz |
| --- | --- |
| Seta, Enter, Espaço ou uma letra | abre |
| Setas, Home, End, PageUp, PageDown | muda o item, pulando os desabilitados |
| Letras | vai ao item que começa com elas |
| Enter, Espaço ou Tab | escolhe |
| Esc | fecha sem escolher |

### `as:` com um componente que envolve o campo

Hoje o `as:` exige que o componente tenha `model`. Passa a aceitar também o que
não tem `model` e tem `<%= content %>`: o helper escreve o elemento nativo dele
dentro da tag. Vale para qualquer kit, em `f.input`, `f.textarea`, `f.select` e
`f.checkbox`. Um componente sem `model` e sem `content` segue sendo erro no boot.

## Protótipo

Rodado no Chromium, na página `/ui` do teste ponta a ponta, e desfeito:

- abre e fecha pelo mouse e pelo teclado, busca pela letra e pula o
  desabilitado;
- continua aberto, no mesmo item, quando a página redesenha;
- a escolha chega ao state e aos outros campos ligados a ele;
- o `required` barra o envio e o foco vai ao botão; clicar no `<label>` também;
- dentro do `ui-dialog`, Esc fecha só a lista;
- numa janela de 390 por 300 px, a lista cabe na tela;
- uma opção nova no `<select>` aparece na lista.

O protótipo envolveu o `f.select` à mão. O `as:` sem `model` e os grupos no
`f.select` não foram testados. Firefox e Safari também não.

## Estrutura

**`gems/boto-rb-ui`**

- `src/components/select.rb` e `src/views/_components/select.html.erb`: o
  componente, só com `content` e o hook.
- `src/assets/hooks/select.js`: o botão, a lista e o teclado (200 linhas no
  protótipo).
- `src/assets/application.css`: as classes `ui-select-*`.

**`gems/boto-rb-web`**

- `form_helpers/options.rb`: os grupos.
- `form_helpers/component.rb` e `markup.rb`: o `as:` que envolve o campo.

**`site/`**, nas duas línguas: a seção Select no kit, com exemplo ao vivo, e os
grupos e o `as:` em Formulários.

## Versão

Minor, na mesma versão que publica a `boto-rb-ui` (CHANGELOG, Unreleased).

## Performance

- **No boot:** os grupos são escritos uma vez, com as opções.
- **Por request:** cada `ui-select` é uma raiz com um snapshot pequeno, sem
  estado e sem as opções. Pela medição da 0083, uma raiz custa cerca de 11 µs e
  0,6 KB. Vale para formulários; numa tabela com um select por linha, o
  `<select class="ui-input">` custa zero.
- **No navegador:** o hook tem 2,7 KB em gzip e só é baixado na página que usa
  o `ui-select`. O runtime não cresce.
- **CSS:** o kit inteiro fica com 1,6 KB em gzip (limite de 3 KB).
- **Listas longas:** a lista tem um elemento por opção. Acima de algumas
  centenas, o caminho é uma busca (Combobox).

## Segurança

- Os textos entram na lista por `textContent`, nunca como HTML.
- Os nomes dos grupos passam pelo mesmo escape das opções.
- Nenhum `style` ou script inline: a posição é escrita pelo CSSOM, que a CSP do
  `:secure_headers` permite.

## Compatibilidade

A `boto-rb-ui` ainda não foi publicada. O `<select class="ui-input">` continua
como é. No CHANGELOG, em Added: o `ui-select`, os grupos do `f.select` e o
`as:` com um componente que envolve o campo.

## Testes planejados

- **`boto-rb-web`:** Hash de Hashes vira `<optgroup>`, com escape; Hash simples,
  pares e valores seguem iguais; o `as:` envolve o campo, e recusa o componente
  sem `model` e sem `content`.
- **`boto-rb-ui`:** o componente renderiza o conteúdo e o hook; o CSS fica na
  camada e no limite.
- **Ponta a ponta:** cada item do protótipo, mais o erro 422, uma lista longa e
  o tema escuro.
- **Navegadores:** a CI passa a rodar os testes do `ui-select` também no Firefox
  e no WebKit, porque ser igual em todos é o motivo do componente.

## Fora de escopo

- **Busca dentro da lista** (Combobox) e **escolha múltipla:** um
  `<select multiple>` dentro do `ui-select` fica nativo.
- **Lista com o item escolhido por cima da caixa** (`alignItemWithTrigger`): ela
  abre abaixo, ou acima quando falta espaço.
- **Ícone ou imagem dentro da opção.**
- **O seletor do sistema no celular:** o `ui-select` mostra a lista do kit
  também lá. Quem prefere o do sistema usa o `<select class="ui-input">`.

## Alternativas descartadas

- **Só CSS, com o select personalizável dos navegadores**
  (`appearance: base-select`): sem JavaScript e sem snapshot, mas no Firefox a
  lista continua a do sistema. Descartada pelo Caio, que quer a mesma lista em
  todo navegador.
- **Componente com `model` e `[options]`:** refaria o que o `<select>` já dá
  (`required`, envio, grupos, `disabled`) e poria as opções no snapshot.
- **`hook` direto no `<select>`:** o redesenho não toca o interior de um
  elemento com hook, então uma lista de opções vinda de um state não mudaria.
- **Posição pelo CSS (anchor positioning):** o suporte nos navegadores não foi
  conferido, e o hook já precisa medir a lista para limitar a altura.
- **Só Ruby, com states e o `popover`:** testado. Abre, muda de item e escolhe
  sem JavaScript escrito à mão e sem request, mas não abre com a seta, não rola
  até o item, não busca por letra e perde o `required` nativo. Pode voltar se o
  Boto ganhar ações em Ruby que rodam no navegador; o uso do `ui-select` não
  mudaria.
