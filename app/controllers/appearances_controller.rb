# frozen_string_literal: true

# The My DRS theme switch. It writes only the theme cookie. See
# docs/dark-mode.md.
class AppearancesController < ApplicationController
  before_action { raise CanCan::AccessDenied unless current_user }

  def update
    if params[:theme] == ColorTheme::DARK
      cookies.permanent[ColorTheme::COOKIE] = { value: ColorTheme::DARK, httponly: true,
                                                same_site: :lax, secure: request.ssl? }
    else
      cookies.delete(ColorTheme::COOKIE)
    end

    redirect_to my_drs_path(anchor: 'appearance'), status: :see_other
  end
end
