# frozen_string_literal: true

require 'rails_helper'
require 'axe-rspec'

# Runs axe-core against the rendered pages, which is where most WCAG failures
# live: a label a helper never emitted, a landmark the layout lacks, a name
# computed from an icon. The template linters cannot see any of those.
#
# Each page runs as the least privileged user who can open it.
module AxeAudit
  # The target is WCAG 2.0 AA; the 2.1 and 2.2 rules stay because the site
  # already meets them (docs/accessibility.md). axe leaves the 2.2 rules out
  # unless they are named.
  TAGS = %i[wcag2a wcag2aa wcag21a wcag21aa wcag22aa].freeze

  # Recorded contrast exceptions, excluded from color-contrast alone and still
  # checked by every other rule. docs/accessibility.md gives the justification.
  CONTRAST_EXCEPTIONS = ['.btn-warning', '.thumb-type-pill'].freeze

  STAFF_NUID = '000000002'
end

RSpec.describe 'Accessibility', :browser, type: :system do
  before(:all) do
    Current.nuid = AtlasFixtures::ADMIN_NUID
    @community = create_community(public: true)
    @collection = create_collection(@community.id, public: true)
    @work = create_work(@collection.id, public: true)
    @dwc_work = create_work(@collection.id, public: true)
    AtlasRb::Resource.put_dwc(@dwc_work.id, Rails.root.join('spec/fixtures/files/dwc-record.xml').to_s,
                              nuid: AtlasFixtures::ADMIN_NUID)
    @set = AtlasRb::Compilation.create('Axe audit set', nuid: AtlasFixtures::ADMIN_NUID)
    @replaced_work = create_work_with_replaced_file(@collection.id)
    @load_report = create_paged_load_report
    # Unread, so the inbox renders its row checkboxes and Mark all as read.
    @message = Message.create!(subject: 'Axe audit message', recipient_nuid: AxeAudit::STAFF_NUID)
  end

  # Local records, not Atlas ones, so the rollback that clears each example
  # does not reach them.
  after(:all) do
    @load_report&.iptc_ingests&.delete_all
    @load_report&.destroy
    Loader.find_by(slug: 'axe-audit')&.destroy
    MessageReceipt.where(message: @message).delete_all
    @message&.destroy
  end

  # One row past a page, so the report renders its pager, plus a row with
  # warnings and a failed row, so the history's progress notes render in
  # their tones.
  def create_paged_load_report
    loader = Loader.create!(slug: 'axe-audit', display_name: 'Axe Audit Loader',
                            group: 'northeastern:drs:repository:loaders:axe-audit', root_collection: 'neu:root')
    LoadReport.create!(loader: loader, source_filename: 'batch.zip', status: :completed).tap do |report|
      (LoadReportRows::PER_PAGE + 1).times do |n|
        report.iptc_ingests.create!(source_filename: format('img_%04d.jpg', n), status: :completed,
                                    idempotency_key: SecureRandom.uuid)
      end
      %w[completed_with_warnings failed].each do |status|
        report.iptc_ingests.create!(source_filename: "#{status}.jpg", status: status, idempotency_key: SecureRandom.uuid)
      end
    end
  end

  # Public before the Blob lands, so a guest can read the Blob, and its row
  # carries the version chip and the File history card renders.
  def create_work_with_replaced_file(parent_id)
    image = Rails.root.join('spec/fixtures/files/image.png').to_s
    work = create_work(parent_id, public: true)
    AtlasRb::Blob.create(work.id, image, 'image.png', nuid: AtlasFixtures::ADMIN_NUID)
    noid = AtlasRb::Work.assets(work.id, nuid: AtlasFixtures::ADMIN_NUID).first.noid
    AtlasRb::Blob.update(noid, image, nuid: AtlasFixtures::ADMIN_NUID)
    work
  end

  # A wrong path renders an error page, and axe passes most of those, so the
  # audit would report a page it never saw. Fail on the page instead.
  def expect_audited_page
    expect(page).to have_css('#main-container')
    expect(page).to have_no_css('.error-page')
  end

  def expect_axe_clean
    expect_audited_page
    expect(page).to be_axe_clean.according_to(*AxeAudit::TAGS).skipping(:'color-contrast')
    expect(page).to be_axe_clean.checking_only(:'color-contrast')
                                .excluding(*AxeAudit::CONTRAST_EXCEPTIONS)
  end

  # The dark theme is for signed-in users only, so only their pages get a dark
  # pass. The cookie goes in after sign-in, which leaves the browser on the site.
  def self.audits(user, pages, dark: false)
    context "as #{user || 'a guest'}#{', in the dark theme' if dark}" do
      before do
        sign_in_as(send(user)) if user
        page.driver.browser.manage.add_cookie(name: ColorTheme::COOKIE.to_s, value: ColorTheme::DARK) if dark
      end

      pages.each do |label, path|
        it "#{label} passes axe" do
          visit instance_exec(&path)
          expect(page).to have_css('html[data-bs-theme="dark"]', visible: :all) if dark
          expect_ace_themed(dark)
          expect_axe_clean
        end
      end
    end
  end

  # Ace loads after the page and injects its theme's CSS, so an audit that runs
  # first sees only the plain <pre> and passes whatever the theme's colours are.
  def expect_ace_themed(dark)
    return unless page.has_css?('#editor', wait: false)

    expect(page).to have_css(dark ? '.ace_editor.ace-github-dark' : '.ace_editor.ace-eclipse')
  end

  def staff_nuid = AxeAudit::STAFF_NUID

  audits nil, {
    'the home page'    => -> { root_path },
    'search results'   => -> { search_catalog_path(q: 'test') },
    'zero results'     => -> { search_catalog_path(q: 'zzqqxxnothing') },
    'advanced search'  => -> { '/catalog/advanced' },
    'the communities'  => -> { '/communities' },
    'the people index' => -> { '/people' },
    'the genres'       => -> { '/genres' },
    'the terms'        => -> { '/terms' },
    'a community'      => -> { "/communities/#{@community.id}" },
    'a collection'     => -> { "/collections/#{@collection.id}" },
    'a work'           => -> { "/works/#{@work.id}" },
    'a replaced file'  => -> { "/works/#{@replaced_work.id}" },
    'Darwin Core tab'  => -> { "/works/#{@dwc_work.id}#darwin-core" },
    'the sign-in page' => -> { atlas_login_path }
  }

  staff_pages = {
    'My DRS'             => -> { '/my_drs' },
    'the sets'           => -> { '/sets' },
    'a new set'          => -> { '/sets/new' },
    'the inbox'          => -> { '/inbox' },
    'a new message'      => -> { '/inbox/new' },
    'the search history' => -> { '/catalog/search_history' }
  }

  admin_pages = {
    'a collection, admin' => -> { "/collections/#{@collection.id}" },
    'the deposit form'    => -> { "/collections/#{@collection.id}/works/new" },
    'a new collection'    => -> { "/collections/#{@collection.id}/collections/new" },
    'the work upload'     => -> { "/works/#{@work.id}/upload" },
    'the XML editor'      => -> { "/xml/editor/#{@work.id}" },
    'the admin dashboard' => -> { '/admin' },
    'the ledger'          => -> { '/admin/ledger' },
    'the people registry' => -> { '/admin/people' },
    'a new person'        => -> { '/admin/people/new' },
    'the groups'          => -> { '/admin/groups' },
    'a new group'         => -> { '/admin/groups/new' },
    'the loaders'         => -> { '/admin/loaders' },
    'a new loader'        => -> { '/admin/loaders/new' },
    'maintenance'         => -> { '/admin/maintenance' },
    'impressions'         => -> { '/admin/impressions' },
    'reparent'            => -> { '/admin/reparent' },
    'tombstones'          => -> { '/admin/tombstones' },
    'the file finder'     => -> { '/admin/files' },
    'associations'        => -> { '/admin/associations' },
    'linked members'      => -> { '/admin/linked_members' },
    'impersonation'       => -> { '/admin/impersonation' },
    'deposit triage'      => -> { '/admin/deposit_triage' },
    'fixity'              => -> { '/admin/fixity?state=never' },
    'work health'         => -> { "/admin/work_health?noid=#{@work.id}" },
    'a set Sentinel'      => -> { "/sets/#{@set['id']}/edit?tab=sentinel" },
    'the load history'    => -> { '/loaders/axe-audit/loads' },
    'a paged load report' => -> { "/loaders/axe-audit/loads/#{@load_report.id}" },
    'a filtered report'   => -> { "/loaders/axe-audit/loads/#{@load_report.id}?status=completed" }
  }

  # axe skips what is not displayed, so each edit pane needs its own visit. The
  # fragment opens the pane, and the tab set comes from the helper so a new tab
  # is audited without an edit here.
  edit_tabs = EditTabsHelper::TABS.flat_map do |klass, keys|
    fixture = { 'Work' => :@work, 'Collection' => :@collection, 'Community' => :@community }.fetch(klass)
    (keys - EditTabsHelper::STANDALONE).map do |key|
      ["the #{klass.downcase} #{key} tab", lambda {
        "/#{klass.downcase.pluralize}/#{instance_variable_get(fixture).id}/edit##{key}"
      }]
    end
  end

  [false, true].each do |dark|
    audits :staff_nuid, staff_pages, dark: dark
    audits :admin_nuid, admin_pages, dark: dark
    audits :admin_nuid, edit_tabs.to_h, dark: dark
  end

  # The test environment points Solid Queue at the primary database, which has
  # no queue tables. The live probes would fail there and abort the example's
  # transaction, and the layout's next query would raise. A down service and a
  # queue snapshot also render every section the page has.
  context 'as admin_nuid, with the system health probes stubbed' do
    before do
      sign_in_as(admin_nuid)
      allow(HealthCheck).to receive(:call).and_return(stubbed_health_results)
      allow(JobQueueStats).to receive(:call).and_return(
        JobQueueStats::Snapshot.new(waiting_by_queue: { 'default' => 3 }, oldest_waiting_at: 25.minutes.ago,
                                    running: 1, scheduled: 0, blocked: 0, failed: 2, workers: 1)
      )
    end

    it 'system health passes axe' do
      visit '/admin/health'
      expect_axe_clean
    end
  end

  def stubbed_health_results
    HealthCheck.capabilities.index_with do |key|
      HealthCheck::Result.new(capability: key, service: HealthCheck::SERVICES.fetch(key), ok: key != :records,
                              latency_ms: 5, detail: key == :records ? 'Faraday::ConnectionFailed: refused' : nil)
    end
  end

  # The Health pane's report arrives in a lazy frame after the visit, so the
  # audit above sees only its placeholder. This one waits for the report.
  context 'as admin_nuid, once the work health report has loaded' do
    before { sign_in_as(admin_nuid) }

    it 'the work health report passes axe' do
      visit "/works/#{@work.id}/edit#health"
      expect(page).to have_css('.work-health__grade')
      expect_axe_clean
    end
  end
end
