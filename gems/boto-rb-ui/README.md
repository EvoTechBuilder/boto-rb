# boto-rb-ui

Official UI kit for Boto web views. It ships CSS classes for the native
elements (`ui-button`, `ui-badge`, `ui-alert`, `ui-card`, `ui-table`,
`ui-field`, `ui-input`) and the `ui-dialog` component, a modal built on the
native `<dialog>`. Colors are CSS tokens (`--ui-*`), with a dark theme under
`data-theme="dark"`. The kit has no runtime cost beyond its stylesheet and,
for the dialog, a small hook.

## Installation

```ruby
gem "boto-rb-ui"
```

Then run `bin/boto bundle`. The kit needs `boto-rb-web` in the project.

## Documentation

Classes, tokens and the dialog:
[The official kit](https://evotechbuilder.github.io/boto-rb/guide/views/#the-official-kit).
