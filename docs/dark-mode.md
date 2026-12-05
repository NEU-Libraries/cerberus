# Dark mode

A signed-in reader can switch the DRS to a dark theme from the Appearance card
on My DRS. The light theme is the default, and a guest always gets it.

Source files:

- `app/controllers/concerns/color_theme.rb` (reads the choice)
- `app/controllers/appearances_controller.rb` (writes it)
- `app/helpers/blacklight_helper.rb` (`html_tag_attributes`, which puts it on `<html>`)
- `app/helpers/stylesheets_helper.rb` (the tracked `color-theme` meta tag)
- `app/views/my_drs/_appearance.html.haml` (the switch)
- `app/assets/stylesheets/_colors.scss` (the `$dark-*` tokens and Bootstrap's dark variables)
- `app/assets/stylesheets/_theme.scss` (the `--drs-*` custom properties)
- `app/assets/stylesheets/_tonal_buttons.scss` (the tonal buttons' dark fill, edge and label)
- `app/javascript/preview_controllers/ace_theme.js` (the Ace theme for each)
- `public/ace/theme-github_dark.js` (the dark Ace theme, vendored)
- `spec/requests/appearances_spec.rb`
- `spec/assets/color_contrast_spec.rb` (the dark ratios)
- `spec/system/accessibility_spec.rb` (the dark axe pass)

## How the choice is kept

The choice lives in a long-lived `drs_theme` cookie, not in a table. Cerberus
builds the User from the session and has no users table, so a cookie needs no
migration. The cost is that the choice is per browser, not per person.

`ColorTheme#dark_theme?` is true only for a signed-in user who holds the
cookie. A guest who signs out keeps the cookie but gets the light theme, because
guest pages are the ones a shared cache may hold, and a cached dark copy would
reach every other guest.

The switch acts for the real person, `current_user`, not for the effective user,
so an admin who is impersonating someone keeps their own theme.

## How the theme reaches the page

The server renders `data-bs-theme="dark"` on `<html>`. Bootstrap's dark block
keys on that attribute and sets `color-scheme: dark`, so native controls and
scrollbars follow too. Because the attribute is in the HTML as sent, the page
never paints light first and then flashes dark, which a script applying the
theme after load would do.

Blacklight 9.3's layout carries its own dark-mode script, which follows the
operating system's setting. `CatalogController` sets
`config.dark_mode_support = false`, so that script never renders, and the
theme follows only the switch.

The switch's form submits with Turbo off. A Turbo visit replaces `<body>` and
leaves the old `<html>` in place, so the new theme would not show until the
next full page load.

For the same reason, every page carries `<meta name="color-theme">` with
`data-turbo-track="reload"`, beside the stylesheet signature that
`StylesheetsHelper#layout_stylesheet_tags` renders. A visit whose response
carries a different theme, such as the redirect after signing out, makes Turbo
do a full page load, so the new `<html>` arrives with it.

## Styling for both themes

A Sass variable such as `$gray-300` compiles to one fixed colour, so a rule
that names one is light in both themes. `_theme.scss` publishes every colour
token as a custom property, with the light value on `:root` and the dark value
under `[data-bs-theme="dark"]`. Stylesheets name the property.

| Write | Not |
|---|---|
| `var(--drs-gray-300)`, `var(--drs-white)`, `var(--drs-well-bg)` | `$gray-300`, `$white`, `$well-bg` as a fill or border |
| `var(--drs-text-subtle)`, `var(--drs-link-blue)` | `$text-subtle`, `$link-blue` |
| `var(--drs-blue-text)` for brand blue as text | `color: $blue` or `color: $primary` |
| `bg-body`, `bg-body-tertiary` in a view | `bg-white`, `bg-light` |

`$white` stays as a label on a coloured fill, such as a solid button or a
badge, because that label is white in both themes. Accent tones, such as the
audit and ledger tones, also stay as they are; what changes is what they mix
with.

### Tints and chip labels

A tint mixes its tone toward `--drs-tint-base`: white in the light theme, the
card surface in the dark one. A chip's label mixes toward `--drs-shade-base`,
black or white, and scales its tone's share by `--drs-shade-keep`:

```scss
background-color: color-mix(in srgb, var(--tone) 12%, var(--drs-tint-base));
color: color-mix(in srgb, var(--tone) calc(85% * var(--drs-shade-keep)), var(--drs-shade-base));
```

The scale is there because the two themes need very different amounts. On a
pale tint, 15% black is enough to clear 4.5:1. On a dark tint the label needs
about half white, so the dark theme sets the scale to 0.5. An accent tone used
directly as text takes the same formula at 100%.

### Contrast

The dark link and `.well` pair is coupled as the light pair is, and the window
is as narrow: body text must stay near white and the `.well` very dark. The
link clears 4.65:1 on the `.well` and 3.15:1 against body text.
`color_contrast_spec.rb` asserts these, the subtle text, the text blue and the
tonal buttons.

The axe audit runs every staff and admin page, and every edit tab, a second
time in the dark theme. It also checks that each page really rendered dark,
so a lost cookie cannot pass as a clean audit.

### The Ace editor

The XML editor and the load preview's viewer take Ace's eclipse theme in the
light theme and GitHub Dark in the dark one. `preview_controllers/ace_theme.js`
chooses between them from `data-bs-theme` on `<html>`. Both files are vendored
under `public/ace/` from the `src-noconflict` build of `ace-builds`. Eclipse
comes from 1.16.0, the version in `vendor/javascript/ace-builds.js`. GitHub Dark
first shipped in 1.21.0, so it comes from that release. It uses only the calls
the 1.16.0 themes use, so it loads on the older core. If you upgrade Ace,
refetch both.

`_layout.scss` adjusts GitHub Dark in three places, each for contrast:

- The editor sits on the card surface. On the theme's own `#24292e` its
  comments read at 4.02:1, and on the card they clear 4.5:1.
- The gutter numbers take the subtle text colour. The theme's own `#7388b5`
  reads at 4.13:1 on the gutter.
- The active line takes the zebra row tone. The theme's navy `#00346E` drops
  comments to 3.35:1, and the row hover tone to 4.11:1.

### What stays light

- **Pictures.** Thumbnails and previews are the depositor's files, shown as
  they are. Their frame changes: its edge, `--drs-thumb-edge`, is a light
  hairline in the dark theme, because a black edge on a dark card reads as a
  hole around the picture.
- **The Library wordmark.** It ships in black only. It is one flat fill, so
  `filter: invert(1)` gives the white mark exactly in the dark theme.
