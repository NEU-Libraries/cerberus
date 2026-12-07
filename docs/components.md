# Components

The app's own ViewComponents, under `app/components/cerberus/`. Each one draws
a piece of markup that many views share, so its classes and spacing live in
one place. [`design.md`](design.md) decides how they look; this page says how
to use them.

Source files:

- `app/components/cerberus/empty_state_component.rb` and its template
- `spec/components/cerberus/` (one spec per component)

## Writing one

- Write the template in HAML, beside the class, so `bin/a11y-lint` checks it.
- Give the component its own spec under `spec/components/cerberus/`. The spec
  owns the markup: the classes, the spacing rules and the ARIA attributes. A
  page's request spec then asserts only what the page decides, such as which
  empty state it shows, and not how that state is drawn.
- Inside a component template, a bare `Collection` is
  `ViewComponent::Collection`. Write `::Collection` for the model.

### `content?` is true for any block

ViewComponent's `content?` reports that a block was given, not that it holds
anything. A HAML block that only sets a slot still captures whitespace. Test
`content.present?` when the component must know whether there is text.

## The empty state

`Cerberus::EmptyStateComponent` is the empty state inside a registry card: an
optional icon, a bold title, a muted hint, and an optional action.

```haml
= render Cerberus::EmptyStateComponent.new(icon: 'fa-tags', title: 'No group names defined') do |empty|
  - empty.with_action do
    = link_to new_admin_group_path, class: 'btn btn-primary btn-sm' do
      %i.fa-solid.fa-plus.me-1{'aria-hidden' => 'true'}
      Name the first group
  A group name maps a Grouper group's identifier to a friendly label.
```

- `icon:` takes the classes after `fa-solid`, such as `'fa-user'` or
  `'fa-arrows-rotate fa-spin'`. `icon_class:` adds a modifier to the icon.
- The block is the hint. Leave it out, or leave it holding only the action,
  and no hint line is drawn.
- The last text line takes the gap above the action. A title followed by a
  hint sits tight to it.

Use it for an empty registry card. A search with no results in the catalog
uses `.empty-container-state` instead; see [`design.md`](design.md).
