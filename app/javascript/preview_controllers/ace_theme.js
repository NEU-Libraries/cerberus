// The server renders the reader's theme onto <html>, and a theme change always
// reloads the page, so reading it once when an editor connects is enough.
// Both themes are vendored under public/ace/; see docs/dark-mode.md.
export function aceTheme() {
  return document.documentElement.dataset.bsTheme === 'dark'
    ? 'ace/theme/github_dark'
    : 'ace/theme/eclipse';
}
