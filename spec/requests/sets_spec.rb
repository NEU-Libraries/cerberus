# frozen_string_literal: true

require 'rails_helper'

# End-to-end over the real test Atlas: compilations are created through
# AtlasRb against atlas-test (the stock 000000002 / 000000004 users exist
# there), and the contents resolution runs against the same Solr the app
# uses. SetResolver's recipe semantics are specced in detail at the service
# level; this file covers the HTTP surface: gates, CRUD, the recipe
# mutations, and the show-page render.
RSpec.describe 'Sets', type: :request do
  include Devise::Test::IntegrationHelpers

  let(:curator) do
    User.new(email: 'dps@example.com', password: 'password',
             nuid: '000000002', role: 'privileged',
             groups: ['northeastern:drs:repository:staff'])
  end
  let(:guest_user) do
    User.new(email: 'guest@example.com', password: 'password',
             nuid: '000000001', role: 'guest', groups: [])
  end
  let(:other_user) do
    User.new(email: 'loader@example.com', password: 'password',
             nuid: '000000003', role: 'loader',
             groups: ['northeastern:drs:repository:loaders:marcom'])
  end

  def nuid = '000000002'
  def mods(kind) = "/home/cerberus/web/spec/fixtures/files/#{kind}-mods.xml"

  def make_set(title = 'Civil Rights Materials')
    AtlasRb::Compilation.create(title, nuid: nuid)
  end

  # My Sets has no title filter, and Atlas pages it A to Z. A set an example
  # must find there needs a title that sorts ahead of every other set this run
  # has made.
  def make_first_page_set(title)
    make_set("Aa #{title}")
  end

  describe 'access gates' do
    it 'redirects anonymous visitors to sign in for the index' do
      get '/sets'
      expect(response).to redirect_to(new_user_session_path)
    end

    it 'rejects guest sessions with 403 (guests cannot curate sets)' do
      sign_in guest_user
      get '/sets'
      expect(response).to have_http_status(:forbidden)
    end

    it 'redirects anonymous picker requests to sign in' do
      get '/sets/picker', params: { work_id: 'abc1234' }
      expect(response).to redirect_to(new_user_session_path)
    end

    it '404s an unknown set id' do
      sign_in curator
      get '/sets/zzzzzzz'
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'CRUD' do
    before { sign_in curator }

    it 'lists my sets on the index' do
      set = make_first_page_set('Index Fixture Set')
      get '/sets'
      expect(response.body).to include(set['title'])
      expect(response.body).to include(set_path(set['id']))
    end

    # Atlas orders the listing by title, ignoring case, before it paginates.
    # The "aa" prefix keeps these on the first page, ahead of every other set
    # this run has made. They are created in A-to-Z order, so newest first
    # would reverse them, and a case-sensitive sort would put AAB first.
    it 'lists my sets by title, ignoring case' do
      ['aaa Title Order', 'AAB Title Order', 'aac Title Order'].each { |title| make_set(title) }
      get '/sets'
      titles = response.parsed_body.css('.sets-table tbody tr td:first-child a').map { |a| a.text.strip }
      expect(titles.grep(/Title Order/)).to eq(['aaa Title Order', 'AAB Title Order', 'aac Title Order'])
    end

    it 'mounts a lazy works-count frame per index row' do
      set = make_first_page_set('Counted Set')
      get '/sets'
      expect(response.body).to include(works_count_set_path(set['id']))
    end

    it 'creates a set and lands on its page' do
      post '/sets', params: { set: { title: 'Brand New Set', description: 'For testing' } }
      expect(response).to have_http_status(:redirect)
      follow_redirect!
      expect(response.body).to include('Brand New Set')
    end

    it 're-renders the form with the Atlas message on a blank title' do
      post '/sets', params: { set: { title: '', description: '' } }
      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'updates title and description' do
      set = make_set('Before Rename')
      patch "/sets/#{set['id']}", params: { set: { title: 'After Rename', description: 'now described' } }
      follow_redirect!
      expect(response.body).to include('After Rename')
    end

    it 'destroys a set' do
      set = make_set('Doomed Set')
      delete "/sets/#{set['id']}"
      expect(response).to redirect_to(sets_path)
      get "/sets/#{set['id']}"
      expect(response).to have_http_status(:not_found)
    end

    it 'breadcrumbs the edit page from My Sets, through the set' do
      set = make_set('Crumbed Set')
      get "/sets/#{set['id']}/edit"
      crumbs = response.parsed_body.css('nav[aria-label="breadcrumb"] .breadcrumb-item')
      expect(crumbs.map { |c| c.text.strip }).to eq(['My Sets', 'Crumbed Set', 'Edit set'])
      expect(crumbs[0].at_css('a')['href']).to eq(sets_path)
      expect(crumbs[1].at_css('a')['href']).to eq(set_path(set['id']))
      expect(crumbs[2]['class']).to include('active')
      expect(crumbs[2]['aria-current']).to eq('page')
      expect(crumbs[0..1].pluck('aria-current')).to all(be_nil)
    end

    # A rejected save re-renders the form, not a redirect, so the trail has to
    # be built again there.
    it 'keeps the edit trail when a save is rejected' do
      set = make_set('Rejected Save Set')
      allow(AtlasRb::Compilation).to receive(:update).and_raise(AtlasRb::CompilationError, 'refused')
      patch "/sets/#{set['id']}", params: { set: { title: 'Renamed', description: '' } }
      expect(response).to have_http_status(:unprocessable_content)
      crumbs = response.parsed_body.css('nav[aria-label="breadcrumb"] .breadcrumb-item')
      expect(crumbs.map { |c| c.text.strip }).to eq(['My Sets', 'Rejected Save Set', 'Edit set'])
    end

    it 'keeps the edit trail when a sharing save is rejected' do
      set = make_set('Rejected Share Set')
      allow(AtlasRb::Compilation).to receive(:update).and_raise(AtlasRb::CompilationError, 'refused')
      patch "/sets/#{set['id']}", params: { set: { form: 'sharing', edit_users: [] } }
      expect(response).to have_http_status(:unprocessable_content)
      crumbs = response.parsed_body.css('nav[aria-label="breadcrumb"] .breadcrumb-item')
      expect(crumbs.map { |c| c.text.strip }).to eq(['My Sets', 'Rejected Share Set', 'Edit set'])
    end

    it 'breadcrumbs the set page from My Sets, with the set as the current crumb' do
      set = make_set('Trail Set')
      get "/sets/#{set['id']}"
      crumbs = response.parsed_body.css('nav[aria-label="breadcrumb"] .breadcrumb-item')
      expect(crumbs.map { |c| c.text.strip }).to eq(['My Sets', 'Trail Set'])
      expect(crumbs[0].at_css('a')['href']).to eq(sets_path)
      expect(crumbs[1]['class']).to include('active')
      expect(crumbs[1]['aria-current']).to eq('page')
      expect(crumbs[1].at_css('a')).to be_nil
    end

    # A search on the set page adds a query string, which must not turn the
    # current crumb back into a link.
    it 'keeps the set as the current crumb under a search' do
      set = make_set('Searched Set')
      get "/sets/#{set['id']}", params: { q: 'lake' }
      current = response.parsed_body.at_css('nav[aria-label="breadcrumb"] .breadcrumb-item.active')
      expect(current&.text&.strip).to eq('Searched Set')
    end
  end

  describe 'recipe + show page' do
    # Built once for the group: examples here mutate the Set's recipe, never the
    # material it points at, so rebuilding this hierarchy per example only added
    # six more Atlas resources per example to the shared test store. The `let`
    # wrappers keep examples reading `collection` rather than `@collection`.
    before(:all) do
      @community  = public_container(AtlasRb::Community, nil)
      @collection = public_container(AtlasRb::Collection, @community.id)
      @work_one   = public_work(@collection.id)
      @work_two   = public_work(@collection.id)
      @lone_work  = public_work(public_container(AtlasRb::Collection, @community.id).id)
    end

    let(:community)  { @community }
    let(:collection) { @collection }
    let(:work_one)   { @work_one }
    let(:work_two)   { @work_two }
    let(:lone_work)  { @lone_work }

    before { sign_in curator }

    # "+ New set" in the Add-to-set picker used to open a blank form: the new set
    # came out empty and the user landed on it, not back on their results.
    describe 'New set from the picker' do
      let(:results_page) { '/catalog?q=anything' }

      it 'says on the form that the chosen work will be added, and carries it' do
        get new_set_path(work_id: lone_work.id, return_to: results_page)

        expect(response.body).to include('will be added to this set when you create it')
        expect(response.body).to include(%(name="work_id" value="#{lone_work.id}"))
        expect(response.body).to include(%(name="return_to" value="#{results_page}"))
      end

      it 'creates the set holding the work and returns to the results' do
        post '/sets', params: { set: { title: 'Picked Set' }, work_id: lone_work.id, return_to: results_page }

        expect(response).to redirect_to(results_page)
        expect(flash[:notice]).to include('Picked Set', 'work added')
        created = AtlasRb::Compilation.list(q: 'Picked Set', nuid: nuid)['compilations'].find { |c| c['title'] == 'Picked Set' }
        expect(AtlasRb::Compilation.find(created['id'])['included_works']).to include(lone_work.id)
      end

      it 'includes a chosen collection' do
        post '/sets', params: { set: { title: 'Collection Set' }, collection_id: collection.id }

        created = AtlasRb::Compilation.list(q: 'Collection Set', nuid: nuid)['compilations']
                                      .find { |c| c['title'] == 'Collection Set' }
        expect(AtlasRb::Compilation.find(created['id'])['included_collections']).to include(collection.id)
      end

      it 'ignores an off-host return_to and lands on the new set' do
        post '/sets', params: { set: { title: 'Offsite Set' }, work_id: lone_work.id,
                                return_to: 'https://evil.example/phish' }

        expect(response.location).to start_with("#{request.base_url}/sets/")
      end
    end

    # The page always renders rows, so a Gallery toggle would do nothing. Sets
    # edit their own copy of the Blacklight config, so the catalog keeps it.
    it 'offers no gallery view on the Set page, while the catalog keeps one' do
      set = make_set('Toggle Set')
      post "/sets/#{set['id']}/works", params: { work_id: lone_work.id }

      get "/sets/#{set['id']}"
      expect(response.body).to include('result-row')
      expect(response.body).not_to include('view=gallery')

      get "/collections/#{collection.id}"
      expect(response.body).to include('view=gallery')
    end

    it 'walks the whole flow: include, add, set aside, put back, remove' do
      set = make_set('Flow Set')

      post "/sets/#{set['id']}/collections", params: { collection_id: collection.id }
      post "/sets/#{set['id']}/works",       params: { work_id: lone_work.id }

      get "/sets/#{set['id']}"
      expect(response.body).to include('Flow Set').and include('added directly')
      # The definition lives on the Manage page, not the set's own page.
      expect(response.body).not_to include('Hidden works')

      get "/sets/#{set['id']}/edit"
      expect(response.parsed_body.at_css('#definition-tab').text.strip).to eq('Definition')
      expect(response.body).to include('Hidden works')

      # set one collection-sourced work aside: it leaves the rows, the chip
      # count diverges, and the teaching toast carries fresh counts + Undo
      post "/sets/#{set['id']}/aside",
           params: { work_id: work_one.id, title: 'Work One', chip: collection.id }
      follow_redirect!
      expect(response.body).to include('drs-toast')
        .and match(%r{Hid\s+<b>Work One</b>\s+from this set})
        .and match(%r{</b>, which is still in your set})
        .and include('still in your set')
      # A live region that arrives already holding its text is not announced,
      # so the toast's status region must render empty for the script to fill.
      toast = response.parsed_body.at_css('.drs-toast')
      expect(toast['role']).to be_nil
      expect(toast.at_css('[role="status"]').text).to be_empty
      # The per-collection count is drawn in the definition, on the Manage page.
      get "/sets/#{set['id']}/edit"
      expect(response.body).to include('1</span><span class="of"> of 2')

      # put it back from the toast's Undo: back on the set, divergence gone
      delete "/sets/#{set['id']}/aside/#{work_one.id}"
      expect(response).to redirect_to(set_path(set['id']))
      get "/sets/#{set['id']}/edit"
      expect(response.body).not_to include('of 2</span>')

      # put back from the Manage page returns to its Definition tab
      post "/sets/#{set['id']}/aside", params: { work_id: work_one.id, title: 'Work One', chip: collection.id }
      delete "/sets/#{set['id']}/aside/#{work_one.id}", params: { return_to: 'manage' }
      expect(response).to redirect_to(edit_set_path(set['id'], tab: 'definition'))

      # remove the include from the Manage page; only the direct add remains
      delete "/sets/#{set['id']}/collections/#{collection.id}"
      expect(response).to redirect_to(edit_set_path(set['id'], tab: 'definition'))
      get "/sets/#{set['id']}"
      expect(response.body).to include('added directly')
      get "/sets/#{set['id']}/edit"
      expect(response.body).to include('No collections included.')
      expect(response.body).not_to include('of 2')
    end

    it 'scopes a keyword search to the set contents' do
      set = make_set('Search Set')
      post "/sets/#{set['id']}/collections", params: { collection_id: collection.id }
      get "/sets/#{set['id']}", params: { q: 'zzz-no-such-term-zzz' }
      expect(response).to have_http_status(:ok)
    end

    describe 'the Add-to-set picker' do
      it 'marks included, set-aside, and addable states per set' do
        set = make_set('Picker Set')
        post "/sets/#{set['id']}/collections", params: { collection_id: collection.id }
        post "/sets/#{set['id']}/aside",       params: { work_id: work_one.id, title: 'Work One' }

        get '/sets/picker', params: { collection_id: collection.id, q: 'Picker Set' }
        expect(response.body).to include('Already in this set')

        get '/sets/picker', params: { work_id: work_one.id, q: 'Picker Set' }
        expect(response.body).to include('Hidden in this set — put it back from Manage, on the Definition tab')

        get '/sets/picker', params: { work_id: lone_work.id, q: 'Picker Set' }
        expect(response.body).to include("/sets/#{set['id']}/works")
      end

      it 'marks a work already covered by an included collection as :covered, not addable' do
        set = make_set('Coverage Set')
        post "/sets/#{set['id']}/collections", params: { collection_id: collection.id }

        # work_two lives under `collection` (now in the set) but was never added
        # individually — it should read as already-included, with no add button.
        get '/sets/picker', params: { work_id: work_two.id, q: 'Coverage Set' }
        expect(response.body).to include('via a collection it contains')
        expect(response.body).not_to include("/sets/#{set['id']}/works")
      end

      it 'filters rows by title and reports empty matches' do
        make_set('Findable Set')
        make_set('Other Curation')

        get '/sets/picker', params: { work_id: lone_work.id, q: 'findable' }
        expect(response.body).to include('Findable Set')
        expect(response.body).not_to include('Other Curation')

        get '/sets/picker', params: { work_id: lone_work.id, q: 'zzz-nope' }
        expect(response.body).to include('No sets match')
      end

      # Created in A-to-Z order, so newest first would reverse them, and a
      # case-sensitive sort would put Banana first.
      it 'lists sets by title, ignoring case' do
        ['apple Picker Order', 'Banana Picker Order', 'cherry Picker Order'].each { |title| make_set(title) }
        get '/sets/picker', params: { work_id: lone_work.id, q: 'Picker Order' }
        titles = response.parsed_body.css('.picker-row .nm').map { |nm| nm.text.strip }
        expect(titles).to eq(['apple Picker Order', 'Banana Picker Order', 'cherry Picker Order'])
      end

      it 'paginates past one page of sets' do
        12.times { |i| make_set(format('Bulk Set %02d', i)) }
        get '/sets/picker', params: { work_id: lone_work.id }
        expect(response.body).to match(/1 of \d+/)
        get '/sets/picker', params: { work_id: lone_work.id, page: 2 }
        expect(response).to have_http_status(:ok)
        expect(response.body).to include('picker-row')
      end

      it 'rejects a picker request with neither noid param' do
        get '/sets/picker'
        expect(response).to have_http_status(:bad_request)
      end

      it 'mounts the row icon and work-kind modal in a collection contents listing' do
        get "/collections/#{collection.id}"
        expect(response.body).to include('Add to Set')
          .and include("add-to-set-#{work_one.id}")
          .and include('Filter your sets by title')
          .and include('New set')
      end

      it 'mounts the collection-kind modal with the live-subtree hint on community rows' do
        get "/communities/#{community.id}"
        expect(response.body).to include("add-to-set-#{collection.id}")
          .and include('including any new works added to the collection in the future')
      end

      it 'mounts the row affordance on gallery-view cards too' do
        get "/collections/#{collection.id}", params: { view: 'gallery' }
        expect(response.body).to include('Add to Set')
          .and include("add-to-set-#{work_one.id}")
      end
    end

    # v1's "Save files for later": the works on a results page, into a set,
    # confirmed with counts first.
    describe 'Add page to set' do
      def confirm(set, works)
        get "/sets/#{set['id']}/page_works", params: { work_ids: works.map(&:id) }
      end

      it 'offers the button on a results page that holds works' do
        get "/collections/#{collection.id}"
        expect(response.body).to include('Add page to set')
        expect(response.parsed_body.css('#add-page-to-set input[name="work_ids[]"]').pluck('value')).to include(work_one.id)
      end

      # The modal holds back until its frame has loaded, so it opens at its
      # final size rather than growing as the sets arrive.
      it 'holds the modal back until its set list has loaded' do
        get "/collections/#{collection.id}"
        modal = response.parsed_body.at_css('#add-page-to-set')
        expect(modal['data-controller']).to eq('lazy-modal')
        expect(modal.at_css('turbo-frame#set-picker-page[data-lazy-modal-target="frame"]')).to be_present
      end

      it 'leaves the button off a page with no works on it' do
        get "/communities/#{community.id}"
        expect(response.body).not_to include('Add page to set')
      end

      # A set's own page would offer its works to a set: a set fed into itself.
      it 'leaves the button off a set page' do
        set = make_set('Self-Feeding Set')
        post "/sets/#{set['id']}/collections", params: { collection_id: collection.id }
        get "/sets/#{set['id']}"
        expect(response.body).to include(work_one.id)
        expect(response.body).not_to include('Add page to set')
      end

      it 'keeps the button from anyone who does not curate sets' do
        sign_out curator
        get "/collections/#{collection.id}"
        expect(response.body).not_to include('Add page to set')
      end

      it 'lists sets as links to the confirmation, not as adds' do
        set = make_set('Page Pick Set')
        get '/sets/page_picker', params: { work_ids: [work_one.id, lone_work.id], q: 'Page Pick Set' }
        hrefs = response.parsed_body.css('a.picker-row').pluck('href')
        expect(hrefs).to include(confirm_page_works_set_path(set['id'], work_ids: [work_one.id, lone_work.id]))
        expect(response.body).not_to include(add_work_set_path(set['id']))
      end

      it 'refuses a page picker request with no works' do
        get '/sets/page_picker'
        expect(response).to have_http_status(:bad_request)
      end

      it 'counts the works already in the set, directly, through a collection, or hidden' do
        set = make_set('Counting Set')
        post "/sets/#{set['id']}/collections", params: { collection_id: collection.id }
        post "/sets/#{set['id']}/aside",       params: { work_id: work_two.id, title: 'Work Two' }

        confirm(set, [work_one, work_two, lone_work])
        expect(response.body).to include('Add 1 work from this page to “Counting Set”?')
          .and include('1 work is already in it, and will be skipped.')
          .and include('1 work is hidden in it, and will stay hidden.')
          .and include('Add 1 work')
      end

      it 'offers no add when every work is already in the set' do
        set = make_set('Full Set')
        post "/sets/#{set['id']}/works", params: { work_id: lone_work.id }

        confirm(set, [lone_work])
        expect(response.body).to include('Every work on this page is already in “Full Set”.')
        expect(response.body).not_to include(add_page_works_set_path(set['id']))
      end

      # Counted again on the POST, so only what is still missing is queued.
      it 'queues only the works not yet in the set' do
        set = make_set('Queued Set')
        post "/sets/#{set['id']}/collections", params: { collection_id: collection.id }

        expect do
          post "/sets/#{set['id']}/page_works", params: { work_ids: [work_one.id, lone_work.id] }
        end.to have_enqueued_job(SetBulkAddJob).with(set_noid: set['id'], work_ids: [lone_work.id])
        expect(flash[:notice]).to include('Adding 1 work to “Queued Set”.')
      end

      it 'queues nothing when every work is already in the set' do
        set = make_set('Nothing Left Set')
        post "/sets/#{set['id']}/works", params: { work_id: lone_work.id }

        expect do
          post "/sets/#{set['id']}/page_works", params: { work_ids: [lone_work.id] }
        end.not_to have_enqueued_job(SetBulkAddJob)
        expect(flash[:notice]).to include('Nothing to add')
      end

      it 'refuses the confirmation to someone who cannot edit the set' do
        set = make_set('Not Yours Set')
        sign_in other_user
        confirm(set, [lone_work])
        expect(response).to have_http_status(:forbidden)
      end
    end

    describe 'the works-count tally' do
      def tally_text = response.body.gsub(/<[^>]+>/, ' ').squish

      it 'resolves the recipe to a gated count, honoring set-asides' do
        set = make_set('Tally Set')
        post "/sets/#{set['id']}/collections", params: { collection_id: collection.id }
        get "/sets/#{set['id']}/works_count"
        expect(tally_text).to eq('2 Works')

        post "/sets/#{set['id']}/aside", params: { work_id: work_one.id }
        get "/sets/#{set['id']}/works_count"
        expect(tally_text).to eq('1 Work')
      end

      it 'reports an empty recipe as zero' do
        set = make_set('Empty Tally Set')
        get "/sets/#{set['id']}/works_count"
        expect(tally_text).to eq('0 Works')
      end
    end

    it 'hides the row affordance from anonymous visitors' do
      sign_out curator
      get "/collections/#{collection.id}"
      expect(response.body).not_to include('add-to-set-')
    end

    it 'hides manage affordances from a non-owner with read access' do
      set = make_set('Owned Set')
      AtlasRb::Compilation.update(set['id'],
                                  permissions: { read: ['public'], edit: [], edit_users: [] },
                                  nuid:        nuid)
      sign_in other_user
      get "/sets/#{set['id']}"
      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include(set_aside_set_path(set['id']))
      expect(response.body).not_to include(edit_set_path(set['id']))
    end

    it 'refuses the edit page to a non-owner with read access, who could never save it' do
      set = make_set('Owned Set')
      AtlasRb::Compilation.update(set['id'],
                                  permissions: { read: ['public'], edit: [], edit_users: [] },
                                  nuid:        nuid)
      sign_in other_user
      get edit_set_path(set['id'], tab: 'export')
      expect(response).to have_http_status(:forbidden)
    end

    it 'still opens the edit page to a person granted edit access' do
      set = make_set('Shared Set')
      AtlasRb::Compilation.update(set['id'],
                                  permissions: { read: ['public'], edit: [], edit_users: [other_user.nuid] },
                                  nuid:        nuid)
      sign_in other_user
      get edit_set_path(set['id'])
      expect(response).to have_http_status(:ok)
    end
  end

  describe 'navbar user menu' do
    # The name block (and so the menu) only renders for users with a
    # parseable name — mirror that here, unlike the other fixtures.
    def named_user(role:, nuid:)
      User.new(email: "#{role}@example.com", password: 'password', name: 'Dee Ps',
               nuid: nuid, role: role, groups: ['northeastern:drs:repository:staff'])
    end

    it 'puts My Sets behind the split-button caret for a curator' do
      sign_in named_user(role: 'privileged', nuid: '000000002')
      get '/sets'
      expect(response.body).to include('dropdown-toggle-split')
        .and include('My Sets')
    end

    it 'adds Admin to the menu for admins' do
      sign_in named_user(role: 'admin', nuid: '000000004')
      get '/sets'
      expect(response.body).to include('dropdown-toggle-split')
      expect(response.body).to include(admin_root_path)
    end

    it 'keeps the plain name link for guests' do
      sign_in User.new(email: 'guest@example.com', password: 'password', name: 'Gee Uest',
                       nuid: '000000001', role: 'guest', groups: [])
      get '/'
      expect(response.body).not_to include('dropdown-toggle-split')
    end
  end

  describe 'visibility' do
    it 'serves a public set to an anonymous visitor' do
      set = make_set('Public Set')
      AtlasRb::Compilation.update(set['id'],
                                  permissions: { read: ['public'], edit: [], edit_users: [] },
                                  nuid:        nuid)
      get "/sets/#{set['id']}"
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Public Set')
    end

    # The label swap is the feedback for sighted readers; the status region
    # beside the button is the feedback for screen readers. An aria-label on
    # the button would hide the swap from them.
    it 'gives the copy link button a status region and no aria-label' do
      set = make_set('Copyable Public Set')
      AtlasRb::Compilation.update(set['id'],
                                  permissions: { read: ['public'], edit: [], edit_users: [] },
                                  nuid:        nuid)
      get "/sets/#{set['id']}"
      html = response.parsed_body
      button = html.at_css('[data-controller="clipboard"] button')
      expect(button.text).to include('Copy link')
      expect(button['aria-label']).to be_nil
      expect(html.at_css('[data-controller="clipboard"] > [role="status"]')).to be_present
    end

    # My Sets needs a set curator, so a trail starting there would lead an
    # anonymous visitor to a sign-in page.
    it 'gives an anonymous visitor on a public set no breadcrumb trail' do
      set = make_set('Trail-free Public Set')
      AtlasRb::Compilation.update(set['id'],
                                  permissions: { read: ['public'], edit: [], edit_users: [] },
                                  nuid:        nuid)
      get "/sets/#{set['id']}"
      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('aria-label="breadcrumb"')
    end

    it '403s an anonymous visitor on a private set' do
      set = make_set('Private Set')
      get "/sets/#{set['id']}"
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'sharing (owner-only ACL)' do
    it 'grants groups, individuals, and public visibility from the Sharing tab' do
      sign_in curator
      set = make_set('Shared Set')
      patch "/sets/#{set['id']}", params: {
        mass: 'public',
        set:  { form:        'sharing',
                permissions: { '1' => { group_id: 'northeastern:drs:repository:staff', ability: 'read' } },
                edit_users:  ['000000003'] }
      }
      expect(response).to redirect_to(set_path(set['id']))

      reloaded = AtlasRb::Compilation.find(set['id'], nuid: nuid)
      expect(reloaded['read_groups']).to include('public', 'northeastern:drs:repository:staff')
      expect(reloaded['edit_users']).to include('000000003')
    end

    it 'notifies a newly-granted individual via the inbox' do
      sign_in curator
      set = make_set('Notify Set')
      expect do
        patch "/sets/#{set['id']}", params: { set: { form: 'sharing', edit_users: ['000000003'] } }
      end.to change { Message.where(recipient_nuid: '000000003').count }.by(1)
      expect(Message.where(recipient_nuid: '000000003').last.body).to include('Notify Set')
    end

    it 're-saving an unchanged share notifies no one' do
      sign_in curator
      set = make_set('Idempotent Share')
      patch "/sets/#{set['id']}", params: { set: { form: 'sharing', edit_users: ['000000003'] } }
      expect do
        patch "/sets/#{set['id']}", params: { set: { form: 'sharing', edit_users: ['000000003'] } }
      end.not_to(change { Message.where(recipient_nuid: '000000003').count })
    end

    it 'forbids a non-owner editor from changing sharing' do
      sign_in curator
      set = make_set('Editor-Managed Set')
      AtlasRb::Compilation.update(set['id'],
                                  permissions: { read: [], edit: [], edit_users: ['000000003'] },
                                  nuid:        nuid)
      sign_in other_user
      patch "/sets/#{set['id']}", params: { set: { form: 'sharing', edit_users: [] } }
      expect(response).to have_http_status(:forbidden)
    end

    # The tab names people without their NUIDs; the NUID rides only the hidden
    # field that is saved.
    it 'shows a granted person by name, without their NUID' do
      sign_in curator
      set = make_set('Named Grant Set')
      AtlasRb::Compilation.update(set['id'],
                                  permissions: { read: [], edit: [], edit_users: ['000000003'] },
                                  nuid:        nuid)
      get "/sets/#{set['id']}/edit"
      chip = response.parsed_body.at_css('.set-grant-chip')
      expect(chip.text.strip).to eq(NuidResolver.name_for('000000003'))
      expect(chip.text).not_to include('000000003')
      expect(chip.at_css('input[type=hidden]')['value']).to eq('000000003')
      expect(response.parsed_body.at_css('template .inbox-typeahead__nuid')).to be_nil
    end
  end

  describe 'discovery scopes' do
    it 'lists a set granted to me under Editable / Shared, but not My Sets' do
      set = make_set('Granted To Editor')
      AtlasRb::Compilation.update(set['id'],
                                  permissions: { read: [], edit: [], edit_users: ['000000003'] },
                                  nuid:        nuid)
      sign_in other_user

      get '/sets', params: { scope: 'editable' }
      expect(response.body).to include('Granted To Editor')
      get '/sets', params: { scope: 'shared' }
      expect(response.body).to include('Granted To Editor')
      get '/sets'
      expect(response.body).not_to include('Granted To Editor')
    end

    it 'excludes my own sets from the grant-scoped tabs' do
      sign_in curator
      set = make_first_page_set('My Own Set')
      get '/sets', params: { scope: 'editable' }
      expect(response.body).not_to include(set['title'])
      get '/sets'
      expect(response.body).to include(set['title'])
    end

    it 'treats an unknown scope as My Sets' do
      sign_in curator
      get '/sets', params: { scope: 'bogus' }
      expect(response).to have_http_status(:ok)
    end
  end

  describe 'the edit_users typeahead' do
    before { sign_in curator }

    it 'returns an empty array for a blank query' do
      get '/sets/recipients', params: { q: '' }
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq([])
    end

    it 'returns a JSON array for a query' do
      get '/sets/recipients', params: { q: 'ps' }
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to be_an(Array)
    end

    # The Sharing tab never shows a NUID, so it must not find people by one.
    # The directory itself still matches NUIDs, for the pickers that need it.
    it 'finds no one by a NUID' do
      expect(AtlasRb::User.search('000000003', nuid: nuid).pluck('nuid')).to include('000000003')
      get '/sets/recipients', params: { q: '000000003' }
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq([])
    end
  end

  describe 'collaboration (editor affordances)' do
    it 'shows an edit grantee the manage affordances but not the Sharing tab' do
      set = make_set('Editable Set')
      AtlasRb::Compilation.update(set['id'],
                                  permissions: { read: ['public'], edit: [], edit_users: ['000000003'] },
                                  nuid:        nuid)
      sign_in other_user

      get "/sets/#{set['id']}"
      expect(response.body).to include(edit_set_path(set['id']))

      get "/sets/#{set['id']}/edit"
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Details')
      expect(response.body).not_to include('sharing-tab')
    end
  end

  # --- helpers -------------------------------------------------------------

  def read_public = { 'read' => ['public'] }

  def public_container(klass, parent_id)
    kind = klass.name.demodulize.downcase
    container = klass.create(parent_id, mods(kind), nuid: '000000004')
    AtlasRb::Resource.set_permissions(container.id, read_public, nuid: '000000004')
    container
  end

  def public_work(parent_id)
    work = AtlasRb::Work.create(parent_id, mods('work'), nuid: '000000004')
    AtlasRb::Work.complete(work.id, nuid: '000000004')
    AtlasRb::Resource.set_permissions(work.id, read_public, nuid: '000000004')
    work
  end
end
