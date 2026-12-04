# frozen_string_literal: true

# Request-wide setup, and the breadcrumb builders every controller shares.
# See docs/people-and-routing.md.
class ApplicationController < ActionController::Base
  include Blacklight::Controller
  include InfrastructureOutages
  include Authorizable
  include Tombstoning
  include UnfinishedDepositGate
  include ImpersonationSession
  include OwnProfile
  include StructuralContainers
  include CriticalCssInlining
  include AnswersHead
  include ColorTheme

  # Only the store changes, not the check: re-declaring protect_from_forgery
  # here would move verify_authenticity_token behind the callbacks above it.
  # See docs/identity.md#a-guest-has-no-session.
  self.csrf_token_storage_strategy = ActionController::RequestForgeryProtection::CookieStore.new(:csrf_token)

  before_action do
    I18n.locale = :en
  end

  # Prepended so it runs before any callback that reads Atlas.
  prepend_before_action do
    Current.request_timing = RequestTiming.new
    Current.request_id     = request.request_id
  end

  before_action :store_preferred_view
  before_action :set_current_nuid

  # Included here, not with the concerns above, because its before_action has to
  # run after set_current_nuid: reading the window from Atlas is an authenticated
  # read, and Current.nuid is what the signed assertion carries.
  include MaintenanceGate

  # Authorization is evaluated against the effective user, so an impersonation
  # renders the target's access decisions rather than the real admin's.
  def current_ability
    @current_ability ||= Ability.new(effective_user)
  end

  # `match: :exact` keeps an ancestor whose path is a *prefix* of the current URL
  # (/communities/:id vs /communities/:id/people) a link, instead of letting loaf
  # mark it as the current crumb. The default, :inclusive, is loaf's own.
  def breadcrumbs(id, editing: false, match: :inclusive, result: nil)
    # A stale id reads as nil, which would otherwise raise NoMethodError below.
    result ||= require_resource!(AtlasRb::Resource.find(id))
    item = result.resource
    ancestor_trail(item.ancestors, item: item, match: match)

    if editing
      edit_breadcrumb_tail(item, result.klass)
    else
      add_breadcrumb_for(item.id, result.klass, item.title, match: match)
    end
  end

  # `match: :exact` on the resource crumb: inclusive matching treats
  # /works/:id/edit as "under" /works/:id and would mark it current.
  def edit_breadcrumb_tail(item, klass)
    breadcrumb(item.title, resource_path(klass, item.id), match: :exact)
    breadcrumb("Edit #{klass}", edit_resource_path(klass, item.id))
  end

  # The path for a resource whose type arrived as DATA — from Atlas's `klass`,
  # or from a Solr document. A controller that knows its own type declares it
  # with atlas_resource and reads show_path / edit_path back instead. See
  # docs/people-and-routing.md.
  def resource_path(klass, id, **)
    public_send(:"#{AtlasRoutes.route_for(klass)}_path", id, **)
  end

  def edit_resource_path(klass, id, **)
    public_send(:"edit_#{AtlasRoutes.route_for(klass)}_path", id, **)
  end
  helper_method :resource_path, :edit_resource_path

  def pretty_group(raw_group)
    Group.find_by(raw: raw_group)&.cosmetic || raw_group
  end

  def store_preferred_view
    session[:preferred_view] = params[:view] if params[:view]
  end

  private # ---------------------------------------------------------

    def set_current_nuid
      Current.nuid = current_user&.nuid || Rails.application.config.x.cerberus.guest_nuid
      # nil unless the person has explicitly switched accounts, so atlas_rb sends no
      # acct claim and Atlas resolves the preferred account.
      Current.account_email = session[:account_email]
    end

    # The identity Cerberus-side writes are attributed to: the acting-as target
    # when that session is live, otherwise the authenticated user.
    def attributed_nuid
      Current.on_behalf_of.presence || Current.nuid
    end

    def add_breadcrumb_for(resource_id, klass, title, match: :inclusive)
      breadcrumb(title, resource_path(klass, resource_id), match: match)
    end
end
