---
title: Forms
parent: Web
grand_parent: Gems
lang: en
permalink: /gems/web/forms/
nav_order: 5
---

# Forms

A view builds a form from the `body` of an endpoint (proposal 0069). `form :dish, Endpoint` reads the body's schema at boot, and each scalar field of its first level becomes a state of the view, with the type and the constraints of the field and `required: false`. Each field also gets a `<field>_error` state, and the form gets `dish_errors` for the errors that belong to no field of the form. Lists and nested schemas stay out: the view passes them in the `submit`.

```ruby
class DishSchema < Boto::Schema
  field :name, String, max: 40
  field :quantity, Integer, min: 1
  field :price, BigDecimal, precision: 6, scale: 2, required: false
  field :vegan, Boto::Boolean, required: false
  field :category, String
end

class Shop::Views::Dishes::New < Boto::View
  CATEGORIES = { "main" => "Main course", "dessert" => "Dessert" }.freeze

  form :dish, Shop::Dishes::Create # post "/dishes", body DishSchema

  action def save
    dish = submit(:dish) # nil on a 422
    return unless dish

    browser.navigate("/dishes")
  end
end
```

- **`submit(:dish, **extra)`** clears the errors, sends the fields (and `extra`) as the body with `call_endpoint` and answers the endpoint's return. On a 422 it puts the first message of each field in its `<field>_error`, the other messages in `dish_errors` with their path first (`items[0].quantity must be >= 1`), focuses the first invalid field and answers `nil`. Other errors go up as a `Boto::View::EndpointError`.
- **`reset(:dish)`** empties the fields and clears the errors.
- **`EndpointError#errors`** groups the messages of a 422 by param, for a view that calls `call_endpoint` itself.
- **Refused at boot:** an endpoint with no `body`, a `GET` or `QUERY` endpoint, and a field named like a secret (`password`, `token`, `secret`...): the states go in the snapshot, which is signed but not encrypted.

The template writes the form with helpers. They are rewritten at boot into plain HTML with `[(model)]`, so a field updates what reads it at each key, with no trip to the server:

```erb
<%= form :dish, submit: :save, class: "space-y-5" do |f| %>
  <%= f.errors %>
  <%= f.label :name, "Name" %>
  <%= f.input :name %>
  <%= f.error :name %>
  <%= f.input :quantity %>
  <%= f.input :price %>
  <%= f.checkbox :vegan, "Vegetarian" %>
  <%= f.select :category, CATEGORIES, prompt: "Pick one" %>
  <%= f.submit "Save" %>
<% end %>
<p><%= name %></p>
```

| Helper | What it writes |
|---|---|
| `form :dish, submit: :save` | `<form method="post">` that runs the action, with the `authenticity_token` field |
| `f.input :c`, `f.textarea :c` | the field with `name`, `id="dish_c"`, `[(model)]`, `aria-invalid` and `aria-describedby` |
| `f.checkbox :c, "Label"` | the checkbox inside its label, never `required` |
| `f.select :c, CONSTANT, prompt:` | the options of a Hash, of pairs or of values; a Hash of Hashes makes groups (`<optgroup>`); with a state, `value:` and `label:` name the item's fields |
| `f.label :c, "Text"`, `f.error :c`, `f.errors` | the label, the field's message (hidden while there is none) and the list of the form's errors |
| `f.submit "Text"` | the submit button |

A Hash of Hashes makes one `<optgroup>` per key, with the inner Hash as its options:

```ruby
CATEGORIES = { "Fruits" => { "apple" => "Apple" } }
```

- **From the schema:** `required` for a required field; `type` from the field's type (`number` for `Integer` and `BigDecimal`, `checkbox`, `date`, `datetime-local`, `text`); `min`/`max`, `minlength`/`maxlength`, `pattern`, and `step` from the scale (`0.01` with `scale: 2`). An attribute you pass wins; `required: false` drops it.
- **Arguments:** literals, constants and names of states only, read at boot. Anything else, a field the form does not have, `f.*` out of the form and a form inside another stop the boot with the file and the line.
- **A component in place of a field:** `f.input :name, as: "boto-text-field"` (also `f.textarea`, `f.select` and `f.checkbox`) writes the component's tag, bound to the field's state with `[(model)]` (the component needs a `model`). It passes, as props, only what the component declares among `name`, `id`, `type`, `required`, `min`, `max`, `minlength`, `maxlength`, `step`, `pattern`, `options` and `error` (bound to `<field>_error`). `f.submit "Save", as: "boto-button"` puts the text as the component's content. A component with no `model` but with `<%= content %>` gets the helper's native element as its content, and every option of the call goes to that element: that is how `ui-select` wraps `f.select`. A selector that is not a component, a component with neither `model` nor `<%= content %>`, or a submit component with no `<%= content %>` stops the boot.
- **Without JavaScript:** the helpers' form needs the runtime. For a post that works without it, write the `<form>` by hand (below).

## Forms without JavaScript

A `<form method="post">` works without the runtime: post, redirect and get. The endpoint that receives it has `body Schema, form: true` and `redirects` (see [HTML forms]({{ '/guide/endpoints/' | relative_url }}#html-forms)): it answers `303` and the browser opens the next page with a `GET`. The `:csrf` token goes in a hidden `authenticity_token` field, with `csrf_token`, in any template (view, component or layout). The logout of the `kitchen`'s header:

```erb
<p class="text-sm" data-test="current-user"><%= me.email %> · <% if me.role == "cook" %>cozinheiro<% else %>garçom<% end %></p>
<form method="post" action="/logout">
  <input type="hidden" name="authenticity_token" [attr.value]="csrf_token">
  <button type="submit" class="rounded border px-3 py-1 text-sm">Sair</button>
</form>
```
{: data-file="examples/kitchen/apps/kitchen/src/views/_components/current_user.html.erb" }
