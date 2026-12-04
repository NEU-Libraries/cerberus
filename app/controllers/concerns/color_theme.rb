# frozen_string_literal: true

# The reader's colour theme, chosen on My DRS and kept in a cookie. See
# docs/dark-mode.md.
module ColorTheme
  extend ActiveSupport::Concern

  COOKIE = :drs_theme
  DARK = 'dark'

  included do
    helper_method :dark_theme?
  end

  # A guest always gets the light theme, even with the cookie left over from a
  # signed-in visit: guest pages are the ones a shared cache may hold.
  def dark_theme?
    current_user.present? && cookies[COOKIE] == DARK
  end
end
