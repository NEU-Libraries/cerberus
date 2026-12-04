# Dark mode

A signed-in reader can switch the DRS to a dark theme from the Appearance card
on My DRS. The light theme is the default, and a guest always gets it.

Source files:

- `app/controllers/concerns/color_theme.rb` (reads the choice)
- `app/controllers/appearances_controller.rb` (writes it)
- `app/helpers/blacklight_helper.rb` (`html_tag_attributes`, which puts it on `<html>`)
- `app/helpers/stylesheets_helper.rb` (the tracked `color-theme` meta tag)
- `app/views/my_drs/_appearance.html.haml` (the switch)
- `spec/requests/appearances_spec.rb`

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
