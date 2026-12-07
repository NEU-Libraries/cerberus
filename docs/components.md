# Components

The app's own ViewComponents, under `app/components/cerberus/`. Each one draws
a piece of markup that many views share, so its classes and spacing live in
one place. [`design.md`](design.md) decides how they look; this page says how
to use them.

Source files:

- `app/components/cerberus/registry_card_component.rb` and its template
- `app/components/cerberus/registry_table_component.rb` and its template
- `app/components/cerberus/empty_state_component.rb` and its template
- `app/components/cerberus/chip_component.rb` and its template
- `app/components/cerberus/audit_event_row_component.rb` and its template
- `app/components/cerberus/container_header_component.rb` and its template
- `app/components/cerberus/tombstone_modal_component.rb` and its template
- `app/components/cerberus/group_permissions_component.rb` and its template
- `app/components/cerberus/visibility_control_component.rb` and its template
- `app/components/cerberus/derivative_tier_component.rb` and its template
- `app/components/cerberus/modal_component.rb` and its template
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

## The registry card

`Cerberus::RegistryCardComponent` draws the `.admin-registry` card shell: a
head strip with an icon, a title, a count and actions, over the block, which is
the body. Draw every registry card with it rather than by hand.

```haml
= render Cerberus::RegistryCardComponent.new(icon: 'fa-tags', title: 'Group names', count: pluralize(@total, 'entry')) do |card|
  - card.with_actions do
    = link_to new_admin_group_path, class: 'btn btn-primary btn-sm' do
      %i.fa-solid.fa-plus.me-1{'aria-hidden' => 'true'}
      New group name
  .p-3
    The body.
```

| Argument or slot | Draws |
|---|---|
| `icon:` | The title's icon class. The card always draws it solid, as the design page's icon rule requires. |
| `title:` | The title. Leave it out and the card has no head strip, as for a card that only frames an empty state. |
| `count:` | The muted count after the title. `nil` draws none, so pass `(… if any)` for a count that only shows with results. |
| `meta` slot | Anything else inside the title after the count, such as a name or an identifier chip. |
| `subtitle` slot | The muted line beside the title. The load pages put the loader there. |
| `actions` slot | The buttons at the right of the head. To show them only sometimes, set the slot inside an `- if`. |
| `title_tag:`, `title_class:` | The title's element. A card that is the whole page, such as a message, uses `:h1` with `'h6 mb-0'`, because the page has no other heading. |
| `html:` | Attributes for the outer element: an extra class, or a Stimulus controller's `data`. |

The body is not wrapped. A form page puts it in `.admin-registry__body`, and a
registry page uses `.p-3` sections and a full-width table.

## The registry table

`Cerberus::RegistryTableComponent` draws the `.table-responsive` wrapper, the
`table-borderless admin-registry-table` table and its header row. The block is
the body rows, which it wraps in `tbody`.

```haml
= render Cerberus::RegistryTableComponent.new(columns: ['Title', { label: 'Views', class: 'text-end' }, { label: 'Actions', hidden: true }]) do
  - @rows.each do |row|
    %tr
      …
```

- Each column is a label, or a hash of `label:`, `class:` and `hidden:`.
  `hidden: true` puts the label in `.visually-hidden`. Give an action column a
  hidden label rather than an empty one, so a screen reader can name it.
- The `head` slot takes header cells written by hand, and replaces `columns:`.
  Use it for a select-all checkbox, a column that shows only sometimes, or a
  legend in a header cell.
- The `caption` slot takes the whole `%caption` element.
- `table_class:`, `wrapper_class:` and `html:` add classes to the table and the
  wrapper, and attributes such as an `aria-label` to the table.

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

## Chips

`Cerberus::ChipComponent` draws a chip's markup: a span, a decorative solid
icon and a label, and an optional `clear` link after it.

```haml
= render Cerberus::ChipComponent.new(css_class: 'usage-scope__chip', icon: 'fa-filter', icon_class: 'me-1') do |chip|
  - chip.with_clear do
    = link_to clear_path, class: 'usage-scope__chip-clear', 'aria-label' => 'Clear filter' do
      %i.fa-solid.fa-xmark{'aria-hidden' => 'true'}
  Filtered by: #{label}
```

The chips do not share a look. `css_class:` names the chip's own class, and that
class decides its shape and tone: `ledger-chip` is tinted by kind, `prov` is a
pill, `reparent-type` is plain grey text. So use the component for the markup,
and do not expect it to make two chips look alike.

A space separates the icon from the label. Most chip classes set a flex `gap`,
which absorbs it. Pass `icon_class: 'me-1'` only for a chip whose class sets no
gap and needs more than a space.

`finder_type_chip`, `ledger_kind_chip`, `message_group_chip` and
`set_provenance_badge` render it, so their callers need not change.

## The audit event row

`Cerberus::AuditEventRowComponent` draws one row of the Audit History table.
`audit_events/_history` renders every row in one call with
`with_collection(events, resource_id:)`.

The action picks the row's modifier class from `MODIFIERS`, and the modifier
sets the rail and chip tone. An action missing from the map renders as
`audit-event--generic`, with its name humanised as the label. A new action
therefore needs one map entry for its own tone, plus its label and icon in
`AuditEventsHelper`. Two actions may share a tone: `release_embargo` uses
`update`'s, because it is recorded as a permissions change.

The cells come from `AuditEventsHelper`, because the rights history page and
the ledger use the timestamp, agent and actor helpers too. The Detail cell
carries the change type and a payload summary, which is what makes a bare
`update` readable. The View cell links a permissions row to the rights diff and
a metadata row to the MODS diff, and is empty for a row with no snapshot.

`spec/components/cerberus/audit_event_row_component_spec.rb` covers a row's
content. The history's view spec covers only the shell around the rows.

## The container header

`Cerberus::ContainerHeaderComponent` draws the heading plate of a Collection or
Community page: the thumbnail, the title, the type with its catalog icon, the
description, the scoped search, and the Edit and Delete controls.

- `kind:` is `'Collection'` or `'Community'`. It names the type, picks the
  icon through `document_type_icon`, and words the search box.
- `edit_path:` is `nil` where the user may not edit. The page decides, from
  `@can_edit`.
- `searchable:` offers the scoped search. The pages offer it when the container
  has results or a query is already running, so an empty container shows none.
- The `delete` slot takes the page's tombstone control. Each page gates it by
  its own rule: a community asks `@deletable`, because its empty showcases are
  members Atlas will not tombstone around, and a collection asks whether it has
  results. The gate and its reason stay in the page.

The controls show only to a signed-in user. The breadcrumbs stay in the page's
`:container_header`, above the component.

## The delete confirmation

`Cerberus::TombstoneModalComponent` draws a show page's Delete link and the
confirmation it opens. [`admin.md`](admin.md) covers what a tombstone and a
cascade do; this is how to place one.

- `choose_reason:` takes the page's `chooses_removal_reason?`. It is a
  controller helper that only the tombstoning controllers define, so the page
  passes it in rather than the component reaching for it.
- `cascade:` and `title:` go together, for a container that still holds items.
- `trigger_class:` matches the Edit link beside the trigger: `px-3` on the
  container pages, `px-2` on a Work.
- The dialog opens with Cancel focused, as the design page requires of a
  destructive confirmation. `modal_focus_controller.js` moves the focus once
  Bootstrap has shown the modal, because Bootstrap focuses the modal element
  itself on open. Another modal can use the controller the same way: mark the
  button with `data-modal-focus-target="initial"`.

## The group permissions editor

`Cerberus::GroupPermissionsComponent` draws the group grant editor on the Work,
Collection, Community and Set forms, and on the Sentinel work-access lists.
[`permissions.md`](permissions.md) covers `GrantRow` and what a grant means.

```haml
%div{data: { controller: 'group-permissions', 'group-permissions-resource-value': 'work' }}
  = render Cerberus::GroupPermissionsComponent.new(resource: 'work', grants: @permissions, groups: @groups)
```

- `grants:` and `groups:` are required. A page with two editors, such as a
  Set's Sharing tab beside its Sentinel tab, passes each its own, so no editor
  reads another's instance variables.
- `resource:` is the param key the rows submit under. `noun:` names the thing in
  the sentences when that differs, as `work_access` reads "this work".
- `heading: nil` omits the heading, for a host whose legend already names the
  section.
- The host sets the Stimulus scope on a wrapper, as above.

The editor stacks its rows the way the keyword editor does. Each committed grant
is a row with a red minus. The last row is the entry row: its green plus
promotes the selected group and ability into a new committed row. The entry row
also submits, under the index `new`, so a choice made without pressing plus is
not lost. The server skips a row without a group.

A grant the user may not revoke (`GrantRow#revocable?`) renders as a locked
row: read-only text, hidden fields, and a Locked marker in place of the minus.
It stays visible, because a grant naming someone else's group tells the
depositor who can reach their material. The template's inline comments give the
reason for each part of a locked row; read them before you change one.

## The visibility control

`Cerberus::VisibilityControlComponent` draws the Public/Private control on the
Work, Collection and Community forms and the deposit metadata step.
[`authorization.md`](authorization.md) and [`narrowing.md`](narrowing.md) cover
the rules behind it.

```haml
= render Cerberus::VisibilityControlComponent.new(resource: 'collection', **visibility_state)
```

`visibility_state` is a helper method from `PermissionsForm`. It gathers the
four facts the form setup assigned: whether the resource is public, whether
Public may be offered, whether this user may narrow it, and the private parent.
Pass `creating: true` on a create form, which has no request form below it yet.

The control offers only a choice the user can carry out:

- **Parent private.** Public is not offered, because Atlas refuses a resource
  more visible than its container. A hidden `mass` still submits; the template
  says why.
- **Narrowing not allowed.** A public community, or a collection that holds
  other people's material, stays public for a user who cannot narrow it. The
  page points at the request form instead.
- **Otherwise** the select offers both. A community gets its own copy, because
  its Private hides only its own page.

## The derivative tier

`Cerberus::DerivativeTierComponent` draws one tier row of a Sentinel form's
derivative ladder: the open option, Restrict, and the group picker Restrict
reveals. The Collection and Set Sentinel tabs render it for every tier in
`Sentinel::TIERS`, and `META` names each one.

`open_label:` says what the unrestricted option inherits from, and the
difference matters. On a Collection it is the collection, because a rendition
is never more visible than its container. On a Set it is each Work's own
visibility, because a Set's ACL governs the Set, not the Works in it.

## The modal shell

`Cerberus::ModalComponent` draws a Bootstrap modal's shell: the faded, centred
dialog, its content box, and a header with the title and a close button. The
block supplies the `.modal-body` and any `.modal-footer`, so a form can wrap
both, as the delete confirmation's does.

```haml
= render Cerberus::ModalComponent.new(id: 'downloadsModal', title: 'Downloads', size: 'lg', lazy_url_key: 'downloadsUrl') do
  .modal-body
    %turbo-frame#downloads-modal-frame{data: { 'lazy-modal-target' => 'frame' }}
      …
```

- The title is an `h2` styled `.h5`, so the page's heading order holds. Its id
  is the modal's id with `-label` after it.
- `size:` is `'sm'`, `'lg'` or `'xl'`; `scrollable: true` scrolls the body.
- `lazy_url_key:` wires `lazy_modal_controller.js`, which
  [`design.md`](design.md) describes. Pass the trigger's data key for a modal
  that loads on every open, or `true` for one whose frame loads once. Mark the
  frame with `data-lazy-modal-target="frame"` yourself.
- `content_class:` adds classes to the content box, such as `text-start` where
  the host row is right-aligned.
