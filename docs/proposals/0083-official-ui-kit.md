# 0083: kit de UI oficial (`boto-rb-ui`)

Status: aprovada (2026-12-24). Plano: [2026-12-24-official-ui-kit](../plans/2026-12-24-official-ui-kit.md).
Complementa a [0069](0069-view-forms.md), que criou o mecanismo de kits
(`Boto::Web::UI`, `content`, `model`) e deixou o kit oficial para outra
proposta.

## Problema

Quem cria um projeto `web` começa sem nenhum visual. Os exemplos mostram o
custo: o `kitchen` e o `store` repetem `rounded border px-3 py-1 text-sm` em
cada botão e `mt-1 w-full rounded border px-3 py-2` em cada campo, sem estado
de foco, de erro ou de desabilitado, e sem tokens de cor. Um diálogo modal
pede um hook de JavaScript que cada projeto escreve de novo.

## O que foi verificado

Ruby 4.0.10 com YJIT, `boto-rb-web` da `main`, uma página com 200 botões:

| | Um componente por botão | `<button class="ui-button">` |
| --- | --- | --- |
| Render | 2,2 ms | 0,11 ms |
| HTML | 117 KB | 18 KB |
| Objetos alocados | 17.157 | 2.404 |

- **Cada componente é uma raiz com estado:** snapshot assinado, `data-inputs` e
  um módulo no navegador, mesmo sem nenhum state. É o preço certo para um
  diálogo, não para um botão.
- **A tag do componente envolve o elemento:** dentro de `<table>`, o parser do
  HTML joga `<ui-row>` para fora.
- **`@layer components`:** com Tailwind 4.3.5, sai antes de `utilities`; sem
  Tailwind, o CSS sem camada do projeto vence. Nos dois casos o projeto manda.
- **Evento `close` do `<dialog>`:** não borbulha, e o runtime escuta na raiz do
  componente, então `(close)` não chega.

A pesquisa também achou seis bugs no que a 0069 entregou, reproduzidos no
Chromium ou num teste e corrigidos nesta branch, antes do kit:

- `prop ..., default:` levantava `ArgumentError`, então o kit gerado por
  `boto plugin new --ui` não carregava;
- a prop literal (`variant="ghost"`) era ignorada em silêncio;
- `[track]` num componente era ignorado, e o estado do filho passava para
  outro item quando a lista mudava;
- um componente dentro de outro da mesma tag parava o boot;
- um `<dialog>` aberto com `showModal()` fechava no redesenho da view;
- `Boto::Component.render` não achava o template de um componente de kit.

O `boto check` passou a avisar sobre um atributo que não é prop na tag de um
componente (`class`, `aria-label`), que não chega a nenhum elemento.

## API pública

```ruby
# apps/painel/Gemfile
gem "boto-rb-web"
gem "boto-rb-ui"
```

Depois do `boto bundle`, o CSS do kit entra no CSS do projeto, e o `ui-dialog`
vale nos templates. Não há configuração.

### Classes

O que só tem aparência é uma classe no elemento nativo. Funciona na view, no
componente, no layout e nos helpers de formulário, com `(click)`,
`[disabled]` e `aria-*` como em qualquer tag, e não custa nada por request:

```erb
<section class="ui-card">
  <h2>Pedidos <span class="ui-badge" data-variant="outline">12 abertos</span></h2>
  <table class="ui-table">...</table>
  <button type="button" class="ui-button" data-variant="ghost" (click)="cancel">Cancelar</button>
</section>
```

```erb
<%= form :dish, submit: :save do |f| %>
  <%= f.errors class: "ui-alert", "data-variant": "destructive" %>
  <div class="ui-field">
    <%= f.label :price, "Preço" %>
    <%= f.input :price, class: "ui-input" %>
    <%= f.error :price %>
  </div>
  <%= f.submit "Salvar", class: "ui-button" %>
<% end %>
```

| Classe | Elemento | `data-variant` |
| --- | --- | --- |
| `ui-button` | `<button>` ou `<a>` | `outline`, `ghost`, `destructive`; `data-size="sm"` |
| `ui-badge` | `<span>` | `outline`, `destructive` |
| `ui-alert` | `<div>` | `destructive` |
| `ui-card` | qualquer bloco | |
| `ui-table` | `<table>` | |
| `ui-field` | um bloco com label, campo e erro | |
| `ui-input` | `<input>`, `<textarea>`, `<select>` | |

Sem `data-variant`, vale o visual padrão. O `ui-input` fica com a borda de erro
pelo `aria-invalid` que o `f.input` já escreve, e o erro do
`f.error` (`boto-field-error`) ganha a cor dentro do `ui-field`.

### `ui-dialog`

O único componente, porque é o único com comportamento:

```erb
<button type="button" class="ui-button" (click)="confirming = true">Excluir</button>

<ui-dialog [(model)]="confirming" title="Excluir o prato?">
  <p>Isso não pode ser desfeito.</p>
  <button type="button" class="ui-button" data-variant="destructive" (click)="destroy">Excluir</button>
</ui-dialog>
```

- **`[(model)]`** liga o diálogo a um state da view: `true` abre, `false`
  fecha, e o Esc grava `false`.
- **`title`** é o título visível e o nome acessível.
- É o `<dialog>` nativo com `showModal()`: foco preso, foco devolvido ao
  fechar, Esc e fundo inerte vêm do navegador.

### Mudar o visual

```css
:root {
  --ui-primary: #0f766e;
  --ui-radius: 0.25rem;
}
```

- **Tokens:** `--ui-background`, `--ui-foreground`, `--ui-muted-foreground`
  (texto secundário), `--ui-border`, `--ui-primary`,
  `--ui-primary-foreground`, `--ui-destructive`,
  `--ui-destructive-foreground` e `--ui-radius`.
- **Tema escuro:** com `<html data-theme="dark">`, como o `kitchen` já faz. Um
  token trocado no `:root` vale nos dois temas; para o escuro, troque-o também
  em `[data-theme="dark"]`.
- **O projeto vence sempre:** as regras do kit ficam em `@layer components`.

## Estrutura

**`gems/boto-rb-ui`** (gem nova; depende só da `boto-rb-web`):

```
boto-rb-ui.gemspec, Rakefile, README.md, LICENSE
lib/boto/ui/core/version.rb                 # Boto::UI::Core::VERSION
lib/boto/ui/core/ui.rb                      # Boto::Web::UI.define :core, prefix: "ui"
lib/boto/ui/core/src/components/dialog.rb   # Boto::UI::Core::Components::Dialog
lib/boto/ui/core/src/views/_components/dialog.html.erb
lib/boto/ui/core/src/assets/application.css
lib/boto/ui/core/src/assets/hooks/dialog.js
test/
```

O prefixo é `ui`: `boto` é reservado, e `boto-<nome>` é o seletor que o
`boto g component` dá aos componentes do projeto.

**O diálogo:** o morph congela o interior de um elemento com hook, então o hook
fica num `<span hidden>` irmão do `<dialog>`. Ele lê o state num `data-open`,
chama `showModal()` ou `close()`, e no `close` do navegador dispara `dismiss`,
que borbulha e grava `false`.

**Resto do repositório:** `Gemfile`, `Rakefile` (`GEM_DIRS`), `ci.yml` (build e
push), as skills `release` e `commit`, o site nas duas línguas e o
`CLAUDE.md`. Nada muda na `boto-rb-web` além das correções. O `kitchen` adota o
kit depois da publicação, porque os exemplos citam a versão publicada.

## Versão e roadmap

Minor, na próxima 3.x, como item próprio depois do WebSocket.

## Performance

- **No boot:** o CSS entra no arquivo do projeto, e um componente entra no
  registro.
- **Por request:** zero para as classes. O `ui-dialog` paga um snapshot, como
  todo componente com estado: um por página, não um por linha de tabela.
- **Abrir ou fechar** desenha na hora no navegador; o runtime sincroniza o
  componente com o servidor depois, como faz com toda prop que muda.
- **Runtime JS:** nenhum byte a mais. O hook é um arquivo à parte, só de quem
  usa o diálogo.
- **CSS:** até 3 KB em gzip, conferido num teste.

## Segurança

- **CSP:** nenhum `style` ou script inline; funciona com o padrão do
  `:secure_headers`.
- **Escape:** o `title` e o conteúdo passam pelo escape de todo template.
- **Acessibilidade:** foco visível em todo controle, contraste AA nos pares de
  tokens dos dois temas (conferido num teste), `hidden` respeitado em toda
  classe e nenhuma animação.

## Compatibilidade

- **Semver:** minor. Sem a gem no Gemfile, nada muda na página.
- **API pública:** as classes, os `data-variant`, o `data-size`, os tokens e o
  `ui-dialog` seguem semver.
- **Colisão:** um projeto que já tem um `ui-dialog` para o boot ao instalar a
  gem, com as duas classes nomeadas, como em todo kit.
- **CHANGELOG (Added):** a gem `boto-rb-ui`.

## Testes planejados

- **`boto-rb-ui`:** o kit carrega com o nome e o prefixo; o diálogo renderiza
  título, conteúdo e state; todo seletor do CSS fica na camada; os tokens têm
  contraste AA nos dois temas; o CSS cabe em 3 KB.
- **Ponta a ponta (Playwright):** o diálogo abre, fecha pelo Esc e por uma
  ação, abre de novo, devolve o foco e continua aberto quando a view
  redesenha; um campo inválido ganha a borda de erro; o CSS do projeto vence o
  do kit.

## Fora de escopo

- **Menu, combobox, tooltip, tabs e toast:** pedem teclado, posicionamento ou
  fila própria. Cada um entra quando um projeto real precisar.
- **Fechar o diálogo clicando fora**, ícones e tema que segue o sistema.
- **Copiar o kit para o projeto** (como o `npx shadcn add`): os tokens e o CSS
  do projeto cobrem o ajuste.
- **`boto add web --ui`:** é uma linha no Gemfile.

## Alternativas descartadas

- **Um componente por peça (`<ui-button>`):** 20 vezes mais lento e 6 vezes
  mais HTML, não entra numa tabela e não repassa `class` nem `aria-*`.
- **Componentes `inline`, expandidos no boot no lugar da tag:** a versão
  anterior desta proposta. Resolvia o custo, mas pedia uma palavra nova na DSL
  e uma passagem no compilador com regras próprias de aspas, nomes e conflito
  de atributos, para economizar uma `class` em quatro peças. Saiu na revisão.
- **Kit escrito com classes do Tailwind:** obrigaria todo projeto que usa o
  kit a ter a `tailwindcss-ruby`.
- **Helpers Ruby que devolvem HTML:** a string não tem `(click)` nem
  `[(model)]` (0069).
