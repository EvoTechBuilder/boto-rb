---
title: Creating UI kits
parent: Web
grand_parent: Gems
lang: en
permalink: /gems/web/ui-kits/
nav_order: 10
---

# Creating UI kits

A UI kit is a gem with components, templates, hooks and CSS, written as in a web project. A project uses it by declaring the gem in its own `Gemfile` and running `boto bundle`; the kit's components then work in the project's templates by their tags. The kit is active only in the project that declares the gem, even in `boto run`, where the whole solution shares one process, and the `boto deploy` image takes only the project's gems:

```ruby
gem "boto-ui-acme"
```
{: data-file="apps/painel/Gemfile" }

```erb
<ui-button variant="outline" (click)="cancel">Cancel</ui-button>
```
{: data-file="apps/painel/src/views/orders/index.html.erb" }

- **The tag:** the kit's `selector` with the kit's prefix in front, when it declares one (`Boto::Web::UI.define :acme, prefix: "ui"`): the `button` selector is `<ui-button>`. Without a prefix, the selector is the tag.
- **Hooks:** a kit's hook is named with the kit in front, `hook="acme/autosize"`, and the module is served at `/boto-web/hooks/acme/autosize.js`. The file is `src/assets/hooks/autosize.js` in the gem. The project's own hooks keep their plain names.
- **CSS:** the kit's `application.css` goes into the project's CSS. Without Tailwind it comes first, so the project's rules override it; with Tailwind it comes after `@import "tailwindcss"`, and the kit's folder is scanned as a `@source`. A kit that uses Tailwind classes in a project without `tailwindcss-ruby` stops the boot, with the way to add it.
- **Collision:** two components with the same tag, from two kits or from a kit and the project, stop the boot with both classes and both gems named. `boto check` shows the kits of each web project in one line (`ui kits: acme (boto-ui-acme, prefix ui)`) and fails on a collision.

## Fields grouped with a kit

A kit can group form fields the way the `Field` of shadcn/ui does: its components only have `content`, and the `f.*` helpers go inside them. The label and the error stay with the helpers, because the `aria-describedby` of `f.input` points to the `id` that `f.error` creates:

```erb
<%= form :dish, submit: :save do |f| %>
  <ui-field-set legend="Dish">
    <ui-field description="In reais">
      <%= f.label :price, "Price" %>
      <%= f.input :price, as: "ui-input" %>
      <%= f.error :price, class: "text-sm text-destructive" %>
    </ui-field>
  </ui-field-set>
<% end %>
```
{: data-file="apps/painel/src/views/dishes/new.html.erb" }

```erb
<div class="field grid gap-2"><%= content %>
  <p [hidden]="description.nil?" class="text-sm text-muted-foreground"><%= description %></p>
</div>
```
{: data-file="boto-ui-acme/lib/boto/ui/acme/src/views/_components/field.html.erb" }

```css
/* the invalid state comes from the aria-invalid that f.input writes */
.field:has([aria-invalid="true"]) { color: var(--destructive); }
```
{: data-file="boto-ui-acme/lib/boto/ui/acme/src/views/_components/field.css" }

- **The `f.*` helpers inside a component's content work:** the form is rewritten before the compile, and the content belongs to the view.
- **The invalid state comes from `aria-invalid`,** which `f.input` already writes, so the `ui-field` does not take the error as a prop.
- **The legend is a text `prop`,** because this version has no named slots.
- **A component can draw a field in two ways:** with a `model`, bound by `f.input :c, as:`, or wrapping the field with `content`, as above. See [Forms]({{ '/gems/web/forms/' | relative_url }}).

## Creating a kit

```sh
boto plugin new boto-ui-acme --ui acme --prefix ui
```

The generator creates the kit inside the gem: its `ui.rb` (the marker `Boto::Web::UI` looks for), a `button` component with its template and CSS, the `hooks/` folder, `application.css`, and a test that renders the component with no app. The components load under `Boto::UI::Acme::Components`, so the kit's name stays out of every project's namespace.

```
boto-ui-acme/
├── lib/boto/ui/acme/ui.rb                       # Boto::Web::UI.define :acme, prefix: "ui"
└── lib/boto/ui/acme/src/
    ├── components/button.rb                     # Boto::UI::Acme::Components::Button
    ├── views/_components/button.html.erb        # the template of the component
    ├── views/_components/button.css             # the scoped style of the component
    └── assets/
        ├── application.css                      # global CSS of the kit
        └── hooks/                               # the kit's JavaScript modules
test/components/button_test.rb                   # Boto::Component.render, no app
```
{: data-file="boto-ui-acme/" }

- `--prefix` needs `--ui`, and `boto` is a reserved prefix. The gem's gemspec depends on `boto-rb-web`.
