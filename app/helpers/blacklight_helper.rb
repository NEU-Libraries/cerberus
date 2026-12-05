# frozen_string_literal: true

# Shadows the gem's BlacklightHelper, which Blacklight::Controller adds after
# ApplicationHelper, so an override placed in ApplicationHelper would lose.
# See docs/identity.md#a-guest-has-no-session.
module BlacklightHelper
  include Blacklight::BlacklightHelperBehavior

  # Blacklight's default arguments read search_session, which writes an empty
  # hash into the session even with tracking off. That stores a sessions row for
  # every guest who sees a result list.
  def session_tracking_params(...)
    return {} unless blacklight_config.track_search_session.storage

    super
  end

  # The theme has to be on <html> as the server sends it: set by a script, the
  # page would paint light first and then flash dark. See docs/dark-mode.md.
  def html_tag_attributes
    return super unless dark_theme?

    super.merge('data-bs-theme': ColorTheme::DARK)
  end
end
