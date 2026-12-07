# Design

The DRS look in one phrase is *restrained, librarian/archival, institutional*.
This page holds the rules that make it so: which container a surface gets, the
palette and its coupled tokens, type, icons, tabs, buttons, hover and the
Bootstrap components. Read it before you change a view, a component or a
stylesheet.

Source files:

- `app/assets/stylesheets/_colors.scss` (the palette and the coupled tokens)
- `app/assets/stylesheets/_layout.scss` (the `.well`, and hover without fades)
- `app/assets/stylesheets/_tonal_buttons.scss` (the tonal button variants)
- `app/assets/stylesheets/_admin_registry.scss` (the card shell and identifier chip)
- `app/assets/stylesheets/_search_controls.scss` (the results-controls chrome)
- `app/assets/stylesheets/_file_field.scss` and `app/views/shared/_file_field.html.haml` (file inputs)
- `app/helpers/application_helper.rb` (`document_type_icon`, the catalog's type icon)
- `app/helpers/admin_finder_helper.rb` (`RESOURCE_ICONS`, the admin finder's type chip)
- `app/helpers/pages_helper.rb` (`featured_gateways`, the homepage buttons)
- `app/models/featured_content.rb` (`GENRES`, the genre icons)
- `spec/assets/color_contrast_spec.rb` (the contrast ratios, asserted)

## Container chrome

Pick a container by what the surface **is**, not by how much it needs
bracketing.

| Surface | Chrome | Reference |
|---|---|---|
| A form's fields (label and control) | none: they sit on the pane | Group Permissions, and the Move and Delete tabs in `works/edit` |
| A form footer (Save and Cancel) | `.well.p-3.my-3.rounded-3` | the end of every tab in `works/edit` |
| A tab pane | `.edit-pane`, with an `%h5.pb-2` heading and a `%p.text-muted.small` explainer | the Permissions tab in `works/edit` |
| A standalone form or action page | the `.admin-registry` card shell | `admin/groups/new` |
| A page heading plate | `.container.p-4.my-3.well.rounded-3` on `:container_header` | the People and Communities indexes |
| A ledger surface | the richer `.audit-history` card shell | the Audit History tab |
| An empty state: nothing found, or nothing here yet | `.empty-container-state`, bare and centred: a muted icon, a title, a hint, and for a search a `__steps` list of only the next steps that apply, each with its link | `catalog/_zero_results` |

`.admin-registry` is shared chrome despite its name: the impersonation form, My
DRS and the Inbox all reuse it on surfaces that are not admin pages. Draw it
with `Cerberus::RegistryCardComponent`, and its empty state with
`Cerberus::EmptyStateComponent`; [`components.md`](components.md) covers both.

### The edit pane insets plain content

`.edit-pane` (`_layout.scss`) wraps every edit tab's content. It pads the pane
by `0.5rem` and gives each `.well` and `.alert` inside a matching negative side
margin. So the chrome runs to the pane's edge, and plain content — headings,
explainers, radios, fields, dividers — sits `0.5rem` inside it, off the edge
of the tab row. This is the inset the Set Details tab gets from its `.p-2`.

A pane whose first element is a well starts that well with `mb-3`, not `my-3`.
The pane's padding is the top gap, and a top margin on the first well adds a
second one that no other tab has.

Do not add `px-*` to an edit pane, or wrap its plain sections in a `.p-2` of
their own: the pane already does both jobs, and a second inset doubles it.

### The well is a fill, and only for forms

The `.well` is `background-color: $well-bg` and nothing else. It has no border
and no shadow, and must not gain one. The fill alone makes it read as a panel,
and `$well-bg` is pinned by contrast (see the palette below), so it cannot be
lightened to make up for a weaker edge.

A well reads as "the part of a form you submit". So:

- **Leave a form's fields out of the well.** Labels and controls sit on the
  pane, and only the footer's buttons take the well, as in Group Permissions.
- **Never wrap prose or a read-only readout in a well.** A readout beside a form
  footer looks like part of that form. Give it a bare section under a heading,
  as `works/_download_access` does.
- **Do not wrap a whole standalone page in a well.** Use the card shell.
- **An explainer with the one action it explains may sit in a well**, when that
  action is the form, as in the Set page's "Apply it to this set's works".
- **A warning a pane leaves unbracketed** needs chrome of its own, or it reads as
  more prose: `.alert.alert-warning.py-2.px-3.small.d-flex.align-items-start`,
  before the control it applies to, as in `my_drs/_programmatic_access`.

### The card shell

For a new component that needs a card, match the bordered card shell: `1px
solid $gray-300` and `rounded-3` on a white or off-white fill. Audit history, the
admin registry, the deposit form, Sets and full-text snippets use it.

Either container takes a subtle shadow at most. Avoid heavy drop shadows,
gradients and coloured card backgrounds.

## Palette

The tokens in `_colors.scss` are deliberately desaturated from Bootstrap's
defaults: `$blue: #2666a6` (navy-teal), `$success: #107d67` (a deep
teal-green, not a punchy emerald), `$danger: #c0392b` (a muted brick red), and
the footer `#385775`. Use the SCSS variables rather than hard-coded hex. For a
new tone, such as an audit action colour, derive a desaturated value, not a
Bootstrap one.

**A colour that carries white text must clear 4.5:1 against white.** `$success`
and `$danger` are set to do that, and `color_contrast_spec.rb` asserts it. Check
a new button tone the same way before you use it.

### Four tokens are one coupled system

`$link-blue`, `$well-bg`, `$gray-100` and `$gray-900` are pinned to each other by
two opposing WCAG rules. **Do not hand-tune them.** Ordinary links carry no
underline, so a link must clear 4.5:1 against every background it sits on, which
pushes it darker, and 3:1 against the body text around it, which pushes it
lighter. The window between the two is a few thousandths of relative luminance
wide, and two of the four current ratios are hairlines (4.51 against 4.50, and
3.01 against 3.00).

`spec/assets/color_contrast_spec.rb` asserts all of them. Run it after touching
any of the four. Darkening `$link-blue` to `$blue` looks obvious, and silently
trades one audit failure for another; it has been tried.

Hue is free: contrast depends only on relative luminance, so any hue at the
required lightness works.

### Grey text

**Never set text in `$gray-500`.** It reads about 2:1. Use `$text-subtle`
(`#636b74`) for small labels, hints, captions and eyebrows; it clears 4.5:1 even
on the `.well`. `$gray-600` (Bootstrap's `.text-muted`) passes on white but not on
tinted fills, so prefer `$text-subtle` there too. In a view, `.text-subtle` is
the utility. Decorative icons and disabled controls may stay lighter.

A tinted chip whose label is its own tone, as in the audit history, darkens the
label rather than the tint: mix in black until it clears 4.5:1.

### Links in grey text

A link inside grey hint text keeps its underline. The link colour sits too close
to grey for colour alone to mark it. `.empty-container-state` and `.form-text`
do this already; a new hint surface needs the same rule.

The axe audit in the browser lane checks contrast on every page it visits. The
orange Cancel and the result type pill are recorded exceptions; see
[`accessibility.md`](accessibility.md).

### The dark theme

Every colour has a dark value. Name the `--drs-*` custom property in a
stylesheet, not the Sass variable, which compiles to the light colour in both
themes. [`dark-mode.md`](dark-mode.md) lists the properties, the tint and label
formulas, and the dark contrast rules.

## Typography and numerics

Use Bootstrap's defaults for body text, and add no web fonts. For tabular data,
such as audit rows, NUIDs, file sizes and timestamps, turn on
`font-variant-numeric: tabular-nums`, and consider a monospace chip:
identifiers should look like identifiers, not body words. The registry's
`.admin-registry-table__id` is that chip; extend it rather than restyle one.

## Iconography

Each concept has one Font Awesome solid icon, and no two concepts share one. The
reference is the homepage Featured Content gateways: a button and the heading of
the page it opens show the same icon.

| Concept | Icon | Seen on |
|---|---|---|
| A person | `fa-user` | Faculty & Staff gateway, People index and profile, People registry, a community's Faculty & Staff entry |
| A community | `fa-users` | Communities gateway and index, a community page, the catalog type icon, Community affiliations |
| A collection | `fa-folder-open` | A collection page, the catalog type icon, deposit and loader destinations |
| A work | `fa-file` | The catalog type icon, the admin finder chip |
| A Grouper group | `fa-user-group` | Group and loader forms, the People registry's Groups toggle, the Inbox group chip, the My DRS group count |
| The Group names feature | `fa-tags` | Its dashboard card, registry and form: the labels it manages, not a group |
| A Set | `fa-layer-group` | Every Set page, the My Sets menu entry |
| My DRS | `fa-folder-tree` | The My DRS page and its menu entry |
| A loader | `fa-file-import` | Its dashboard card, the Loader registry, My Loaders and its menu entry, the loader chip on load pages |
| Move (reparent) | `fa-sitemap` | Its dashboard card and pages, the audit "Reparented" row, the Requests "Move" row |
| Health: of the system, or of one Work | `fa-heart-pulse` | The System health and Work health dashboard cards and pages, the grade chip on a Work's Health tab |
| Fixity | `fa-fingerprint` | The Fixity dashboard card and report |
| Why this result? | `fa-magnifying-glass-chart` | Each search result's action rail, for admins, and the dialog it opens. Not `fa-magnifying-glass`, which is search itself |
| Appearance: the colour theme | `fa-circle-half-stroke` | The Appearance card on My DRS |
| A genre | its `FeaturedContent::GENRES` icon | Its homepage gateway, its landing page heading and empty state |

The genre icons are `fa-file-lines` (Research Publications),
`fa-person-chalkboard` (Presentations), `fa-database` (Datasets),
`fa-file-contract` (Technical Reports), `fa-book` (Monographs),
`fa-graduation-cap` (Theses & Dissertations) and `fa-newspaper` (Other
Publications). Because they are taken, a work is `fa-file`, not `fa-file-lines`.

### Choosing an icon for something new

1. If the thing is a concept in the table, use its icon, even where a different
   one looks better in isolation.
2. If it is new, pick an icon no row above uses. Check the table and search
   `app/` for the class before you settle on it.
3. Make it singular or plural by what it shows: one person is `fa-user`, a group
   of people is a community or a Grouper group, each with its own icon.
4. Run `bin/fontawesome-subset` once the class is in the source. The site
   serves only the icons the source names, so a new one renders nothing until
   the build includes it. `spec/lib/font_awesome_subset_spec.rb` fails until
   then. [`font-awesome.md`](font-awesome.md) covers the build.

Icons in context, such as `fa-user` and `fa-building` for personal and corporate
creators, or `fa-user` and `fa-people-arrows` for self and proxy deposit, name a
role on one form rather than a DRS concept, and sit outside the table.

### Why the table looks as it does

- **Faculty & Staff is one person, Communities a group.** v1 drew them that way,
  and the pages they open are headed the same way.
- **Grouper groups are `fa-user-group`, not `fa-users`.** They shared `fa-users`
  with communities. Two figures still read as people and stay distinct from the
  three-figure community icon.
- **The Group names feature keeps `fa-tags`.** It manages the display labels for
  groups, so its icon names the labels, not a group.
- **The multipage ingest mode is `fa-book-open`.** It borrowed the Sets icon; a
  paged object reads as a book.

## Tabs and navigation

The Edit pages use Bootstrap `nav-tabs` with `data-controller="tab-hash"`. Add a
tab by extending that pattern. Do not introduce another navigation idiom.

## Buttons

**Never use `btn-outline-*` or `btn-light`.** An outline button is transparent,
and `btn-light` is the body's own `$gray-100`, so both take the colour of
whatever they sit on and read as text in a box.

**The results controls are the one exception.** The sidebar's Sort, Per page and
Add page to set, and the Add control under a container's results, share a
transparent chrome: near-black label, light translucent border, grey icon and a
faint grey hover. Their menus, and the breadcrumb Add's, open white like the
facet cards beside them, and mark the current choice by weight alone, with no
grey fill. A hovered row turns `$link-blue`. They always sit on the page ground, so the rule's reason does
not apply. The chrome is the `results-control-chrome` mixin in
`_search_controls.scss`, and `.results-control` applies it; use those rather
than a copy, and do not use the chrome anywhere else.

**These menus open to the side, away from the edge they sit on.** The breadcrumb
Add and the sidebar's Sort and Per page open to the right, and the Add control
under the results opens to the left. Each points an arrow back at its toggle,
drawn by the `menu-side-arrow` mixin in `_layout.scss`. Where the side has no
room, as on a phone, the menu drops below and loses the arrow. Sort and Per page
take this from `Cerberus::ResultsDropdownComponent`, which CatalogController
sets as Blacklight's `dropdown_component`.

The navbar's user menu hangs below its caret, so its arrow points up, drawn by
the `menu-top-arrow` mixin. In the phone navbar panel the menu sits under the
name rather than the caret, and takes no arrow.

Give each surface one solid button for its main action: `btn-primary`, or
`btn-success` for Save. Every other button takes a variant from
`_tonal_buttons.scss`:

| Variant | For | Examples |
|---|---|---|
| `btn-tonal-primary` | row and file actions | Download, export, Regenerate, New upload |
| `btn-tonal-secondary` | quiet actions | Copy, Clear, Add to queue, Back links, inactive filter chips |
| `btn-tonal-danger` | destructive actions | Discard, Revoke, Remove |
| `btn-tonal-success` | status chips | "In queue" |

Buttons come in two sizes, the default and `btn-sm`, and no custom ones. A form's
actions (Save, Cancel, and the tab's main action) take the default size on every
tab, so switching tabs never resizes them. `btn-sm` is for actions inside a table
row, a chip group, or a compact toolbar strip such as the Analytics header.

A Cancel that abandons a form is always `btn-warning`, with no icon. Its white
text on orange fails WCAG contrast and is kept as a recorded exception, so do
not put white text on `$warning` anywhere else. A Back link
only navigates, so it is tonal-secondary rather than orange.

Keep the tonal border at full strength. It is what clears WCAG's 3:1 edge
contrast against both the grey page and white cards; a softer border falls to
about 2:1.

## File inputs

Render every file input through `shared/_file_field`, as a layout around the
page's own input:

```haml
= render layout: 'shared/file_field' do
  %input#binary.file-field__input{name: 'binary', type: 'file', required: true}
```

The browser writes the label on its own file button ("Browse…" in Firefox,
"Choose File" in Chrome), and CSS cannot change it. The partial draws a "Choose
file" button and a "No file chosen" line instead, and lays the real input over
both, transparent. So the input keeps everything native: the click, the focus,
drag and drop, and the "Please select a file" message, which points at the
field. `file_field_controller.js` writes the chosen file's name in.

- **Never hide the input with `display: none`.** It would leave the tab order,
  and `required` would have nothing to point at.
- **Pass the input in, do not rebuild it.** A form builder's `f.file_field`
  keeps its name and makes the form multipart, which a hand-written input
  would not.
- `small: true` gives the compact size for a table row, as on Replace a file.
  `extra_class:` adds a spacing class to the field.
- Every file field is a drop target, and shows a dashed blue edge while a file
  is dragged over it.

### Upload progress

Every form that uploads a file shows the measured bar from
`shared/_upload_progress`, not Turbo's time-driven one. Render the panel inside
the form, near its submit button, and wire the form with
`upload_progress_form_data`. [`uploads.md`](uploads.md) covers the wiring and
the two ways a file is sent.

The bar is Bootstrap's `.progress` at its default height, spanning the form. It
is striped and moving while the server works, and red when an upload fails.
`_upload_progress.scss` maps the controller's phase classes onto Bootstrap's,
and gives the dark theme a fill that clears 3:1 against the track.

A loader's ingest report draws the next stage the same way: a Bootstrap
`.progress` in its own row under the report's meta grid, spanning the card.
Draw any new progress bar like these two.

### A click that navigates or saves shows the progress cursor

From a click until the next page renders, the cursor is the progress cursor.
Turbo's bar waits 750 ms before it shows, so on its own a click looks ignored
for that long. The cursor answers at once, and it is the same signal a lazy
modal gives while its frame loads.

The rule in `_layout.scss` keys on the `aria-busy` that Turbo sets, and needs
no JavaScript. It reads two marks:

- **`<html>`, during a visit.** The cursor shows across the page, for each
  link click, Back and Forward.
- **A form, while its request is in flight.** The cursor shows over that form
  only, which includes the Save button under the mouse. The page that follows
  the form's redirect then marks `<html>`, so the cursor carries straight on.

An upload form that sends by XHR leaves Turbo out, so its bar is the only
signal until the next page arrives. A Turbo confirm dialog marks nothing: the
form turns busy only after the user confirms.

Turbo clears each mark only when its own request ends. A visit or submit that
falls back to a full page load leaves the old page marked busy in the browser's
back-forward cache. Back then restores that page, and no request is left to
clear the mark. Turbo's progress bar is frozen the same way, and its trickle
resumes on restore and never finishes. `snapshot_reset.js` clears every mark
and hides the bar on `pageshow`.
`spec/system/busy_cursor_spec.rb` covers the rule, Back and Forward, a search
submit, and that restore.


**Hover must never move or resize the element under the pointer.** No
`translateY` lift, and no change to border width, padding or font weight. The
element's edge slides out from under a resting pointer, the hover drops, the
element slides back, and it flickers.

Signal hover with colour, border and shadow instead, and switch it instantly
rather than fading. A fade that swaps dark text on a pale fill for white on a
dark one passes through a point where the label vanishes. `_layout.scss` turns
off Bootstrap's fade on every `.btn`, so do not add a `transition` to a hover
that changes colour, on a button or anywhere else.

### The one load transition: the Work preview's blur-up

The Work show preview is the exception. While the picture is still arriving, an
overlay blurs it, and it fades out over 0.2 s once the picture lands. This
softens the progressive JPEG scans instead of adding a flash, which is why it
is allowed where a hover fade is not. A picture already loaded, or one that
lands within 100 ms, shows at once with no fade, and reduced motion turns the
fade off. `works/_image` and `_preview_blur_up.scss` hold the mechanism.

Do not copy it onto other images or surfaces without the same reason: a
picture that arrives slowly, in scans, at the size of the page's main content.

## Bootstrap components stay

Build overlays and menus from Bootstrap 5's own components: the modal, toast,
tooltip, dropdown and collapse. Do not replace one with a native platform
element, such as `<dialog>` or the `popover` attribute, or with a hand-built
widget. Bootstrap already handles the focus trap, Esc, and the collapsed
navbar, and a second idiom beside it is one more thing to keep consistent.

Fix a defect inside the Bootstrap markup instead. Guides to the web platform
often say to switch to the native element; take their accessibility and
behaviour rules, and leave the component in place. The rules that have
transferred so far:

- A live region must be in the page, empty, before its text arrives. One that
  loads already holding its text is not announced.
- An `aria-label` must not override a control's visible text. Where it has to
  stay, the visible text must start it.
- A control must not hide itself while it has focus. Use one toggle with
  `aria-expanded`, not two buttons that swap.
- A destructive confirmation focuses Cancel, so a reflexive Enter declines.

Override Bootstrap's styles only for a reason: a rule on this page, or a
defect, such as the collapsed navbar's layout below `md` in `_layout.scss`. Do
not restyle a component because a different look seems nicer.

### Modals animate, and open at their final size

Every modal takes Bootstrap's `.fade`. `$modal-fade-transform` in
`application.scss` makes the animation a zoom rather than a slide.

A modal whose body loads into a turbo-frame must not open until that frame has
loaded. Otherwise the content arrives mid-animation, and the modal visibly
jumps or its text reflows as it grows. `lazy_modal_controller.js` handles
this. Put `data-controller="lazy-modal"` on the `.modal`, and mark the frame
with `data-lazy-modal-target="frame"`. `Cerberus::ModalComponent` sets the
controller from its `lazy_url_key:` argument. The controller has two modes:

| Mode | How to set it | Used by |
|---|---|---|
| Load on every open | `data-lazy-modal-url-key-value` names the trigger's data attribute holding the URL (`downloadsUrl` reads `data-downloads-url`). Closing resets the frame, so the next open asks again. | Downloads, Why this result? |
| Load once | No url key. The frame's own lazy `src` loads on the first open and stays. | Add to set, Add page to set |

While the frame loads, the cursor shows progress and the trigger carries
`aria-busy`. A response slower than a second opens the modal on its
placeholder, so a click never goes unanswered. Because the controller opens
the modal itself, it also returns focus to the trigger on close, which
Bootstrap does only for a modal it opened.

Do not give such a modal a `min-height` to hide the jump. It leaves a short
list sitting in empty space.

Every modal is closed before Turbo caches the page it is leaving. The next
section explains why.

### Back and Forward restore the page as it was cached

Turbo caches a page as it leaves it, and Back or Forward paints that copy
without fetching it again. The order matters. Turbo fires
`turbo:before-cache`, waits one tick, and clones the old `<body>` only after
the new page has rendered and Stimulus has disconnected the old controllers.
So the cache holds whatever `disconnect()` left behind.

That gives two rules for anything that changes the page after it loads:

- **A controller puts its element back as the server rendered it, in
  `disconnect()`.** If the controller rewrites the markup, as video.js does,
  the restored copy otherwise reaches `connect()` holding markup it cannot
  mount on. `av_player_controller.js` saves the server markup and puts it back.
  A controller that keeps state in the markup reads that state back in
  `connect()`, as `metadata_section_clamp_controller.js` does. A controller
  that raises something only once retires it in `disconnect()`, as
  `set_toast_controller.js` does.
- **Code that is not a controller cleans up on `turbo:before-cache`.**
  `app/javascript/cerberus/snapshot_reset.js` closes open modals, dropdowns and
  the phone navbar panel. A restored copy of any of them has no Bootstrap
  instance behind it, so its close button, an outside click and Esc do nothing.
  `turbo_confirm.js` removes its shared modal, so Back never restores a second
  copy under the same ids.

A collapse the reader opened elsewhere, such as a facet, stays open on Back.
It has no instance to lose and closes again on its own toggle.

`spec/system/modal_snapshot_spec.rb` and `spec/system/snapshot_restore_spec.rb`
cover these.

## What not to add

- Tailwind, another CSS framework, or another design system.
- New web fonts.
- Maximalist effects, such as gradient meshes, grain overlays or animated heroes.
  They fight the institutional register the rest of the site sets.

## The reference example: the Audit History tab

When in doubt about how to meet these rules on a new admin, metadata or audit
surface, start from the Audit History tab. It is a forensic ledger that sits
beside Blacklight's search UI without looking like a different product.

- `app/views/audit_events/_history.html.haml`: the card shell with a header
  strip and a gated render.
- `app/components/cerberus/audit_event_row_component.rb`: one row per event.
  Its `MODIFIERS` map picks the row's tone class from the action, with a
  generic fallback, and the cells come from the shared helpers.
- `app/helpers/audit_events_helper.rb`: the formatting helpers (the timestamp
  split, the NUID chip, and the action table with a generic fallback for an
  unknown verb).
- `app/assets/stylesheets/cerberus.scss` (search `audit-history` and
  `audit-event-table`): a left rail drawn with `::before`, and tinted action
  chips driven by a `--audit-action-color` custom property. Adding a tone is one
  map entry and one CSS line. The chip background is derived with
  `color-mix(in srgb, …, white)`; the icon and label take the full tone.
