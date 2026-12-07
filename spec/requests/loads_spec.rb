# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Loads', type: :request do
  include Devise::Test::IntegrationHelpers

  # Each crumb's text, and whether it is a link or the current page.
  def crumbs
    response.parsed_body.css('nav[aria-label="breadcrumb"] li').map do |li|
      [li.text.strip, li.at_css('a') ? :link : :current]
    end
  end

  let!(:marcom_loader) do
    Loader.create!(
      slug:            'marcom',
      display_name:    'Marketing and Communications',
      group:           'northeastern:drs:repository:loaders:marcom',
      root_collection: 'neu:fix-comm-photos-archive'
    )
  end

  let(:guest_user) do
    User.new(email: 'guest@example.com', password: 'password',
             nuid: '000000001', role: 'guest', groups: [])
  end
  let(:standard_user) do
    User.new(email: 'standard@example.com', password: 'password',
             nuid: '000000005', role: 'standard', groups: [])
  end
  let(:staff_user) do
    User.new(email: 'staff@example.com', password: 'password',
             nuid: '000000002', role: 'privileged',
             groups: ['northeastern:drs:repository:staff'])
  end
  let(:marcom_user) do
    User.new(email: 'marcom@example.com', password: 'password',
             nuid: '000000003', role: 'loader',
             groups: ['northeastern:drs:repository:loaders:marcom'])
  end
  let(:admin_user) do
    User.new(email: 'admin@example.com', password: 'password',
             nuid: '000000004', role: 'admin', groups: [])
  end

  describe 'authorization gate (two-tier: role + group)' do
    context 'as :guest (below loader role tier)' do
      before { sign_in guest_user }

      it 'rejects /loaders/marcom/loads with 403' do
        get '/loaders/marcom/loads'
        expect(response).to have_http_status(:forbidden)
      end
    end

    context 'as :standard (below loader role tier)' do
      before { sign_in standard_user }

      it 'rejects /loaders/marcom/loads with 403' do
        get '/loaders/marcom/loads'
        expect(response).to have_http_status(:forbidden)
      end
    end

    context 'as :privileged staff (passes role gate, fails group gate)' do
      before { sign_in staff_user }

      it 'rejects /loaders/marcom/loads with 403 — primary negative sanity check' do
        get '/loaders/marcom/loads'
        expect(response).to have_http_status(:forbidden)
      end
    end

    context 'as :loader in loaders:marcom group (primary positive case)' do
      before { sign_in marcom_user }

      it 'allows /loaders/marcom/loads' do
        get '/loaders/marcom/loads'
        expect(response).to have_http_status(:ok)
      end
    end

    context 'as :admin (admin short-circuit on the group gate)' do
      before { sign_in admin_user }

      it 'allows /loaders/marcom/loads without per-group membership' do
        get '/loaders/marcom/loads'
        expect(response).to have_http_status(:ok)
      end
    end

    context 'unauthenticated' do
      it 'redirects /loaders/marcom/loads to sign-in' do
        get '/loaders/marcom/loads'
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  describe 'unknown loader slug' do
    before { sign_in admin_user }

    it 'renders 404 for a missing loader' do
      get '/loaders/nonexistent/loads'
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'GET /loaders/:slug/loads (history) with past runs' do
    before { sign_in admin_user }

    it 'summarises each run from the report-level counters' do
      report = LoadReport.create!(loader: marcom_loader, source_filename: 'jpgs.zip',
                                  parent_collection_id: 'neu:c1', status: :completed_with_warnings)
      create_list(:iptc_ingest, 4, load_report: report, status: :completed)
      create(:iptc_ingest, load_report: report, status: :completed_with_warnings)
      create(:iptc_ingest, load_report: report, status: :failed)

      get loader_loads_path(marcom_loader)

      progress = response.parsed_body.at_css('tbody td:nth-child(5)')
      expect(progress.at_xpath('./div[1]').text).to eq('4 of 6')
      expect(progress.at_css('.ingest-note--completed_with_warnings').text).to eq('1 with warnings')
      expect(progress.at_css('.ingest-note--failed').text).to eq('1 failed')
    end

    # Started and Finished share one column: the day, then the times.
    it 'shows when each run started and finished in one Ran column' do
      LoadReport.create!(loader: marcom_loader, source_filename: 'jpgs.zip', parent_collection_id: 'neu:c1',
                         status: :completed, started_at: Time.zone.local(2026, 12, 1, 15, 19),
                         finished_at: Time.zone.local(2026, 12, 1, 15, 21))

      get loader_loads_path(marcom_loader)

      headers = response.parsed_body.css('thead th').map { |th| th.text.strip }
      expect(headers).to include('Ran')
      expect(headers).not_to include('Started', 'Finished')
      ran = response.parsed_body.at_css('tbody td:nth-child(6)')
      expect(ran.css('div').map(&:text)).to eq(['2026-12-01', '15:19 – 15:21 EST'])
    end

    # break-all split a file name mid-word; the chip now ends in an ellipsis
    # and keeps the whole name in its title.
    it 'keeps a long archive name on one line, with the whole name in its title' do
      name = 'marcom_fall_2026_batch_03_with_a_long_name.zip'
      LoadReport.create!(loader: marcom_loader, source_filename: name, parent_collection_id: 'neu:c1', status: :completed)

      get loader_loads_path(marcom_loader)

      chip = response.parsed_body.at_css('.admin-registry-table__id--truncate')
      expect(chip['title']).to eq(name)
      expect(chip.text).to eq(name)
    end

    it 'keeps Open and Delete together in one row action group' do
      LoadReport.create!(loader: marcom_loader, source_filename: 'jpgs.zip', parent_collection_id: 'neu:c1', status: :completed)

      get loader_loads_path(marcom_loader)

      group = response.parsed_body.at_css('td.text-nowrap .admin-registry-table__actions')
      expect(group.css('.admin-registry-table__edit').map { |el| el.text.strip }).to eq(%w[Open Delete])
    end

    it 'names who submitted each run and where it went' do
      LoadReport.create!(loader: marcom_loader, source_filename: 'jpgs.zip', creator_nuid: '000000003',
                         parent_collection_id: 'neu:c1', status: :completed)

      get loader_loads_path(marcom_loader)

      expect(response.body).to include('Submitted by', 'Destination', '000000003')
      expect(response.body).to include(%(href="#{collection_path('neu:c1')}"))
      expect(response.body).not_to match(/\d+ batch/)
    end

    it 'reads "N pending" when nothing has finished yet' do
      report = LoadReport.create!(loader: marcom_loader, source_filename: 'jpgs.zip',
                                  parent_collection_id: 'neu:c1', status: :pending)
      create_list(:iptc_ingest, 2, load_report: report, status: :pending)

      get loader_loads_path(marcom_loader)

      expect(response.body).to include('2 pending')
    end

    it 'confirms a canceled upload' do
      get loader_loads_path(marcom_loader, canceled: 1)

      expect(response.body).to include('Upload canceled.')
    end
  end

  # The never-run empty state tells an operator what to bring, so it has to
  # describe the loader in front of them rather than one fixed kind.
  describe 'GET /loaders/:slug/loads (history) with no past runs' do
    before { sign_in admin_user }

    it 'names IPTC-tagged JPEGs for an IPTC loader' do
      get loader_loads_path(marcom_loader)

      expect(response.body).to include('No past uploads')
      expect(response.body).to include('IPTC-tagged JPEGs')
    end

    it 'names a manifest, not IPTC, for an XML loader' do
      loader = Loader.create!(slug: 'xml-history', display_name: 'XML Metadata Loader',
                              group: 'northeastern:drs:repository:loaders:xml',
                              root_collection: 'neu:root', kind: :xml)

      get loader_loads_path(loader)

      expect(response.body).to include('manifest spreadsheet')
      expect(response.body).not_to include('IPTC-tagged JPEGs')
    end
  end

  describe 'GET /loaders/marcom/loads/new' do
    before do
      sign_in marcom_user
      allow(AtlasRb::Collection).to receive(:children)
        .with('neu:fix-comm-photos-archive').and_return(['neu:c1', 'neu:c2', 'neu:w1', 'neu:c3'])
      allow(AtlasRb::Resource).to receive(:find_many).with(['neu:c1', 'neu:c2', 'neu:w1', 'neu:c3']).and_return(
        [OpenStruct.new(noid: 'neu:c1', id: 'neu:c1', klass: 'Collection', title: 'Campus Life (Photographs)'),
         OpenStruct.new(noid: 'neu:c2', id: 'neu:c2', klass: 'Collection', title: 'Athletics (Photographs)'),
         OpenStruct.new(noid: 'neu:w1', id: 'neu:w1', klass: 'Work', title: 'A Stray Work'),
         OpenStruct.new(noid: 'neu:c3', id: 'neu:c3', klass: 'Collection', title: 'Removed (Photographs)', tombstoned: true)]
      )
    end

    it 'renders the form with destinations from Atlas' do
      get '/loaders/marcom/loads/new'
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Campus Life (Photographs)')
      expect(response.body).to include('Athletics (Photographs)')
      # IPTC uploads and runs in one step, so it keeps "Upload".
      expect(response.body).to include('value="Upload"')
      expect(response.body).not_to include('value="Preview"', 'for new file ingests')
    end

    # A Work destination would parent every ingested Work under it.
    it 'offers only live Collections' do
      get '/loaders/marcom/loads/new'
      expect(response.body).not_to include('A Stray Work', 'Removed (Photographs)')
    end
  end

  describe 'POST /loaders/marcom/loads' do
    let(:archive) do
      Rack::Test::UploadedFile.new(
        Rails.root.join('spec/fixtures/files/jpgs.zip'), 'application/zip'
      )
    end

    before do
      sign_in marcom_user
      allow(UnzipJob).to receive(:perform_later)
      allow(FileUtils).to receive(:mkdir_p)
      allow(FileUtils).to receive(:cp)
      allow(AtlasRb::Collection).to receive(:children).with('neu:fix-comm-photos-archive').and_return(['neu:c1'])
      allow(AtlasRb::Resource).to receive(:find_many).with(['neu:c1']).and_return(
        [AtlasRb::Mash.new('noid' => 'neu:c1', 'klass' => 'Collection', 'title' => 'Campus Life')]
      )
    end

    # The dropdown lists only the root's Collections, but the POST can name any
    # NOID, so the server checks it against the same list.
    it 'refuses a destination the dropdown does not list' do
      post '/loaders/marcom/loads',
           params: { load_report: { archive: archive, parent_collection_id: 'neu:elsewhere' } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include('Choose a destination collection from the list.')
      expect(LoadReport.count).to eq(0)
      expect(UnzipJob).not_to have_received(:perform_later)
    end

    # A re-render from a POST marks no crumb current, so the form's own crumb
    # stays a link back to a fresh form.
    it 'keeps the trail on a refused upload, every crumb a link' do
      post '/loaders/marcom/loads',
           params: { load_report: { archive: archive, parent_collection_id: 'neu:elsewhere' } }

      expect(crumbs).to eq([['My Loaders', :link], ['Marketing and Communications', :link], ['New upload', :link]])
    end

    it 'refuses a blank destination' do
      post '/loaders/marcom/loads', params: { load_report: { archive: archive, parent_collection_id: '' } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(LoadReport.count).to eq(0)
    end

    it 'creates a LoadReport linked to the loader' do
      expect do
        post '/loaders/marcom/loads',
             params: { load_report: { archive: archive, parent_collection_id: 'neu:c1' } }
      end.to change(LoadReport, :count).by(1)

      lr = LoadReport.last
      expect(lr.loader).to eq(marcom_loader)
      expect(lr.parent_collection_id).to eq('neu:c1')
      expect(lr.source_filename).to eq('jpgs.zip')
    end

    it 'stamps the creator so finalization can message their inbox' do
      post '/loaders/marcom/loads',
           params: { load_report: { archive: archive, parent_collection_id: 'neu:c1' } }

      expect(LoadReport.last.creator_nuid).to eq(marcom_user.nuid)
    end

    it 'enqueues UnzipJob with the new LoadReport id' do
      post '/loaders/marcom/loads',
           params: { load_report: { archive: archive, parent_collection_id: 'neu:c1' } }
      expect(UnzipJob).to have_received(:perform_later).with(LoadReport.last.id)
    end

    it 'redirects to the LoadReport show page' do
      post '/loaders/marcom/loads',
           params: { load_report: { archive: archive, parent_collection_id: 'neu:c1' } }
      expect(response).to redirect_to(loader_load_path(marcom_loader, LoadReport.last))
    end

    context 'when the archive came ahead of the form over TUS' do
      include_context 'with a scratch uploads root'

      it 'moves the finished upload into the load report’s staging directory' do
        allow(FileUtils).to receive(:mkdir_p).and_call_original
        upload_record = finished_tus_upload(owner: marcom_user.nuid, filename: 'jpgs.zip',
                                            source: Rails.root.join('spec/fixtures/files/jpgs.zip'))

        post '/loaders/marcom/loads', params: { load_report:   { parent_collection_id: 'neu:c1' },
                                                tus_upload_id: upload_record.id }

        report = LoadReport.last
        expect(report.source_filename).to eq('jpgs.zip')
        expect(File).to exist(File.join(uploads_root, 'load_reports', report.id.to_s, 'jpgs.zip'))
        expect(UnzipJob).to have_received(:perform_later).with(report.id)
      end
    end

    it 're-renders :new with 422 when archive is missing' do
      allow(AtlasRb::Collection).to receive(:children).and_return([])
      post '/loaders/marcom/loads', params: { load_report: { parent_collection_id: 'neu:c1' } }
      expect(response).to have_http_status(:unprocessable_content)
      expect(LoadReport.count).to eq(0)
    end
  end

  describe 'GET /loaders/marcom/loads/:id' do
    let!(:load_report) do
      LoadReport.create!(
        loader:               marcom_loader,
        source_filename:      'jpgs.zip',
        parent_collection_id: 'neu:c1',
        status:               :processing
      )
    end

    before { sign_in marcom_user }

    it 'renders the dashboard' do
      get "/loaders/marcom/loads/#{load_report.id}"
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('jpgs.zip')
      expect(response.body).to include('Processing')
    end

    # Regression: the report body lives in a turbo-frame, so its
    # descendant links (per-row "Work", the loader subtitle) must break
    # out to a full-page visit — otherwise Turbo looks for the
    # load_report frame in the linked page, fails to find it, and renders
    # "content missing". target="_top" on the frame is what does that.
    it 'gives the turbo-frame target="_top" so descendant links escape the frame' do
      get "/loaders/marcom/loads/#{load_report.id}"
      # Single turbo-frame on the page, so asserting both attributes are
      # present (order-independently) pins the fix without coupling to the
      # tag helper's attribute ordering.
      expect(response.body).to include('id="load_report"')
      expect(response.body).to include('target="_top"')
    end

    it 'returns 404 for a LoadReport that belongs to a different loader' do
      other_loader = Loader.create!(slug: 'other', display_name: 'Other',
                                    group: 'g', root_collection: 'c')
      other_report = LoadReport.create!(loader:               other_loader,
                                        source_filename:      'x.zip',
                                        parent_collection_id: 'c')
      get "/loaders/marcom/loads/#{other_report.id}"
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'the loader trail' do
    let!(:load_report) do
      LoadReport.create!(loader: marcom_loader, source_filename: 'jpgs.zip', parent_collection_id: 'neu:c1',
                         status: :completed)
    end

    before { sign_in marcom_user }

    it 'ends the history on the loader' do
      get loader_loads_path(marcom_loader)
      expect(crumbs).to eq([['My Loaders', :link], ['Marketing and Communications', :current]])
    end

    it 'keeps the loader current after a canceled upload' do
      get loader_loads_path(marcom_loader, canceled: 1)
      expect(crumbs.last).to eq(['Marketing and Communications', :current])
    end

    it 'ends a report on its archive, under a link back to the history' do
      get loader_load_path(marcom_loader, load_report)
      expect(crumbs).to eq([['My Loaders', :link], ['Marketing and Communications', :link], ['jpgs.zip', :current]])
    end

    # The card head once linked the loader too; the trail is now the one way up.
    it 'links back to the history from the trail alone' do
      get loader_load_path(marcom_loader, load_report)
      links = response.parsed_body.css("a[href='#{loader_loads_path(marcom_loader)}']")
      expect(links.map { |a| a.ancestors('nav').any? }).to eq([true])
    end

    it 'keeps the report current under a status filter' do
      get loader_load_path(marcom_loader, load_report, status: 'failed')
      expect(crumbs.last).to eq(['jpgs.zip', :current])
    end

    it 'ends the upload form on New upload' do
      allow(AtlasRb::Collection).to receive(:children).and_return([])
      allow(AtlasRb::Resource).to receive(:find_many).and_return([])

      get new_loader_load_path(marcom_loader)

      expect(crumbs).to eq([['My Loaders', :link], ['Marketing and Communications', :link], ['New upload', :current]])
    end
  end

  describe 'DELETE /loaders/marcom/loads/:id' do
    let!(:load_report) do
      LoadReport.create!(loader: marcom_loader, source_filename: 'jpgs.zip',
                         parent_collection_id: 'neu:c1')
    end

    before { sign_in marcom_user }

    it "says the upload was canceled when the preview's Discard sends it" do
      delete "/loaders/marcom/loads/#{load_report.id}", params: { discard: 1 }
      expect(response).to redirect_to('/loaders/marcom/loads')
      expect(flash[:notice]).to eq('Upload canceled.')
      expect(LoadReport.exists?(load_report.id)).to be(false)
    end

    it "says the report was deleted when the history list's Delete sends it" do
      delete "/loaders/marcom/loads/#{load_report.id}"
      expect(flash[:notice]).to eq('Load report deleted.')
    end
  end

  # Live-progress affordances: while the background batch is still
  # running the show page must NOT show the terminal "no images" copy
  # (the bug — a freshly-created :pending report flashed it), and the
  # frame must be flagged non-terminal with a poll url so the load-poll
  # Stimulus controller self-refreshes it. Once the report is terminal
  # the copy is correct and the frame is flagged terminal so polling stops.
  describe 'GET /loaders/marcom/loads/:id — live progress affordances' do
    before { sign_in marcom_user }

    %i[pending processing].each do |status|
      context "while the report is #{status} with no ingests yet" do
        let!(:load_report) do
          LoadReport.create!(loader:               marcom_loader,
                             source_filename:      'jpgs.zip',
                             parent_collection_id: 'neu:c1',
                             status:               status)
        end

        it 'shows the in-progress state, not the terminal "no images" copy' do
          get "/loaders/marcom/loads/#{load_report.id}"
          expect(response.body).to include('Extraction in progress')
          expect(response.body).not_to include('No images ingested')
        end

        it 'marks the frame non-terminal and hands the poller the report url' do
          get "/loaders/marcom/loads/#{load_report.id}"
          expect(response.body).to include('id="load_report"')
          expect(response.body).to include('data-controller="load-poll"')
          expect(response.body).to include('data-load-poll-terminal-value="false"')
          expect(response.body).to include(
            %(data-load-poll-url-value="#{loader_load_path(marcom_loader, load_report)}")
          )
        end
      end
    end

    context 'when the report has finished with no ingests' do
      let!(:load_report) do
        LoadReport.create!(loader:               marcom_loader,
                           source_filename:      'empty.zip',
                           parent_collection_id: 'neu:c1',
                           status:               :completed)
      end

      it 'shows the terminal "no images" copy, not the in-progress state' do
        get "/loaders/marcom/loads/#{load_report.id}"
        expect(response.body).to include('No images ingested')
        expect(response.body).not_to include('Extraction in progress')
      end

      it 'marks the frame terminal so the poller stops' do
        get "/loaders/marcom/loads/#{load_report.id}"
        expect(response.body).to include('id="load_report"')
        expect(response.body).to include('data-load-poll-terminal-value="true"')
      end
    end

    context 'while processing with some ingests already finished' do
      let!(:load_report) do
        LoadReport.create!(loader:               marcom_loader,
                           source_filename:      'jpgs.zip',
                           parent_collection_id: 'neu:c1',
                           status:               :processing)
      end

      before do
        create(:iptc_ingest, load_report: load_report, status: :completed)
        create(:iptc_ingest, load_report: load_report, status: :pending)
        create(:iptc_ingest, load_report: load_report, status: :processing)
      end

      it 'renders the determinate progress meter with the processed/total count' do
        get "/loaders/marcom/loads/#{load_report.id}"
        expect(response.body).to include('load-report-progress')
        expect(Capybara.string(response.body)).to have_css('.load-report-progress__total', text: 'of 3')
        expect(response.body).to include('aria-valuenow="1"')
        expect(response.body).to include('aria-valuemax="3"')
      end

      it 'gives every summary tile the count for its status' do
        get "/loaders/marcom/loads/#{load_report.id}"

        tiles = response.parsed_body.css('.ingest-summary__tile').to_h do |tile|
          [tile['class'][/ingest-summary__tile--(\w+)/, 1], tile.css('.ingest-summary__count').text.strip]
        end

        expect(tiles).to eq('total' => '3', 'completed' => '1', 'pending' => '1', 'processing' => '1',
                            'completed_with_warnings' => '0', 'failed' => '0')
      end
    end

    context 'when a terminal report has ingests' do
      let!(:load_report) do
        LoadReport.create!(loader:               marcom_loader,
                           source_filename:      'jpgs.zip',
                           parent_collection_id: 'neu:c1',
                           status:               :completed)
      end

      before { create(:iptc_ingest, load_report: load_report, status: :completed) }

      it 'does not render the in-progress meter' do
        get "/loaders/marcom/loads/#{load_report.id}"
        expect(response.body).not_to include('load-report-progress')
      end
    end
  end

  describe 'GET /loaders/marcom/loads/:id — paging the rows' do
    before { sign_in marcom_user }

    def report_with(rows, status: :completed)
      LoadReport.create!(loader: marcom_loader, source_filename: 'jpgs.zip',
                         parent_collection_id: 'neu:c1', status: status).tap do |report|
        rows.times { |n| create(:iptc_ingest, load_report: report, status: :completed, source_filename: format('img_%04d.jpg', n)) }
      end
    end

    def table_rows = response.parsed_body.css('tbody tr.ingest-row')

    it 'shows the first 50 rows and a pager' do
      report = report_with(LoadReportRows::PER_PAGE + 3)

      get loader_load_path(marcom_loader, report)

      expect(table_rows.size).to eq(LoadReportRows::PER_PAGE)
      expect(response.parsed_body.at_css('nav.paginate-section')).to be_present
    end

    it 'shows the rest on page 2' do
      report = report_with(LoadReportRows::PER_PAGE + 3)

      get loader_load_path(marcom_loader, report, page: 2)

      expect(table_rows.map(&:text).join).to include('img_0052.jpg')
      expect(table_rows.size).to eq(3)
    end

    it 'shows no pager when every row fits on one page' do
      report = report_with(3)

      get loader_load_path(marcom_loader, report)

      expect(response.parsed_body.at_css('nav.paginate-section')).to be_nil
    end

    # Without the page in the poll URL, every reload mid-load would send the
    # reader back to page 1.
    it 'hands the poller the page being read' do
      report = report_with(LoadReportRows::PER_PAGE + 3, status: :processing)

      get loader_load_path(marcom_loader, report, page: 2)

      expect(response.body).to include(%(data-load-poll-url-value="#{loader_load_path(marcom_loader, report, page: 2)}"))
    end
  end

  describe 'GET /loaders/marcom/loads/:id — filtering by status' do
    before { sign_in marcom_user }

    let!(:report) do
      LoadReport.create!(loader: marcom_loader, source_filename: 'jpgs.zip',
                         parent_collection_id: 'neu:c1', status: :completed_with_warnings).tap do |r|
        2.times { |n| create(:iptc_ingest, load_report: r, status: :failed, source_filename: "bad_#{n}.jpg") }
        (LoadReportRows::PER_PAGE + 1).times do |n|
          create(:iptc_ingest, load_report: r, status: :completed, source_filename: format('ok_%04d.jpg', n))
        end
      end
    end

    def html = response.parsed_body
    def table_rows = html.css('tbody tr.ingest-row')
    def tile(status) = html.at_css(".ingest-summary__tile--#{status}")

    it 'shows only the rows with the chosen status, and says how many' do
      get loader_load_path(marcom_loader, report, status: 'failed')

      expect(table_rows.size).to eq(2)
      expect(table_rows.map(&:text).join).not_to include('ok_')
      expect(html.at_css('.ingest-filter-status').text.squish).to include('Showing 2 of 53 rows: Failed')
    end

    it 'presses the active tile, which then submits no status, so it clears the filter' do
      get loader_load_path(marcom_loader, report, status: 'failed')

      expect(tile(:failed)['aria-pressed']).to eq('true')
      expect(tile(:failed)['name']).to be_nil
      expect(tile(:total)['aria-pressed']).to eq('false')
      expect(%w[name value].map { |attr| tile(:completed)[attr] }).to eq(%w[status completed])
    end

    it 'presses Total and shows every row when nothing is filtered' do
      get loader_load_path(marcom_loader, report)

      expect(tile(:total)['aria-pressed']).to eq('true')
      expect(html.at_css('.ingest-filter-status')).to be_nil
    end

    it 'disables a tile with nothing to show' do
      get loader_load_path(marcom_loader, report)

      expect(tile(:pending)).to have_attribute('disabled')
      expect(tile(:failed)).not_to have_attribute('disabled')
    end

    it 'ignores a status that is not one' do
      get loader_load_path(marcom_loader, report, status: 'bogus')

      expect(table_rows.size).to eq(LoadReportRows::PER_PAGE)
      expect(html.at_css('.ingest-filter-status')).to be_nil
    end

    it 'keeps the filter on the pager and in the poll URL' do
      report.update!(status: :processing)

      get loader_load_path(marcom_loader, report, status: 'completed', page: 2)

      expect(table_rows.size).to eq(1)
      expect(html.css('nav.paginate-section a').pluck('href')).to all(include('status=completed'))
      expect(html.at_css('[data-controller="load-poll"]')['data-load-poll-url-value'])
        .to eq(loader_load_path(marcom_loader, report, page: 2, status: 'completed'))
    end

    # Mid-load, a status's last row can move on between the click and the render.
    it 'says so when no rows have the status any more, instead of the empty-load copy' do
      get loader_load_path(marcom_loader, report, status: 'processing')

      expect(response.body).to include('No rows are processing now')
      expect(response.body).not_to include('No images ingested')
    end
  end

  describe 'XML loader dispatch (kind: :xml)' do
    let!(:xml_loader) do
      Loader.create!(slug: 'xml', display_name: 'XML Metadata Loader',
                     group: 'northeastern:drs:repository:loaders:xml',
                     root_collection: 'neu:root', kind: :xml)
    end
    let(:archive) do
      Rack::Test::UploadedFile.new(
        Rails.root.join('spec/fixtures/files/metadata_existing_file.zip'), 'application/zip'
      )
    end

    before do
      sign_in admin_user
      allow(FileUtils).to receive(:mkdir_p)
      allow(FileUtils).to receive(:cp)
      allow(UnzipJob).to receive(:perform_later)
      allow(XmlUnzipJob).to receive(:perform_later)
      # XML/multipage validate the free-entered destination resolves to a Collection.
      allow(AtlasRb::Resource).to receive(:find).with('neu:c1')
                                                .and_return(OpenStruct.new(klass: 'Collection'))
    end

    describe 'POST .../loads' do
      # The archive save is stubbed above, so the real preview would find no
      # archive and block; each example says what the preview concludes.
      let(:open_result) { instance_double(XmlPreview::Result, blocked?: false) }

      before { allow(XmlPreview).to receive(:call).and_return(open_result) }

      # A blocked preview can never be confirmed; left previewing, it read as a
      # load still waiting rather than one that had failed.
      it 'fails a load whose preview is blocked, and runs nothing' do
        allow(XmlPreview).to receive(:call).and_return(instance_double(XmlPreview::Result, blocked?: true))

        post '/loaders/xml/loads', params: { load_report: { archive: archive } }

        lr = LoadReport.last
        expect(lr).to be_failed
        expect(lr).to be_failed_at_preview
        expect(XmlUnzipJob).not_to have_received(:perform_later)
        expect(response).to redirect_to(loader_load_path(xml_loader, lr))
      end

      it 'stages a previewing LoadReport and enqueues no job yet' do
        post '/loaders/xml/loads',
             params: { load_report: { archive: archive, parent_collection_id: 'neu:c1' } }

        lr = LoadReport.last
        expect(lr.loader).to eq(xml_loader)
        expect(lr).to be_previewing
        expect(UnzipJob).not_to have_received(:perform_later)
        expect(XmlUnzipJob).not_to have_received(:perform_later)
        expect(response).to redirect_to(loader_load_path(xml_loader, lr))
      end

      it 're-renders :new with 422 when the destination does not resolve to a Collection' do
        allow(AtlasRb::Resource).to receive(:find).with('neu:work')
                                                  .and_return(OpenStruct.new(klass: 'Work'))
        post '/loaders/xml/loads',
             params: { load_report: { archive: archive, parent_collection_id: 'neu:work' } }
        expect(response).to have_http_status(:unprocessable_content)
        expect(LoadReport.count).to eq(0)
      end

      it 're-renders :new with 422 when the destination NOID is unresolvable' do
        allow(AtlasRb::Resource).to receive(:find).with('bogus').and_return(nil) # atlas_rb returns nil for a 404
        post '/loaders/xml/loads',
             params: { load_report: { archive: archive, parent_collection_id: 'bogus' } }
        expect(response).to have_http_status(:unprocessable_content)
        expect(LoadReport.count).to eq(0)
      end

      it 'stages an upload with no destination, leaving the preview to judge it' do
        post '/loaders/xml/loads', params: { load_report: { archive: archive } }
        expect(LoadReport.last).to be_previewing
        expect(LoadReport.last.parent_collection_id).to be_blank
      end
    end

    describe 'GET .../loads/new' do
      it 'renders the any-collection typeahead, not a children dropdown' do
        get '/loaders/xml/loads/new'
        expect(response).to have_http_status(:ok)
        expect(response.body).to include('data-controller="collection-picker"')
        expect(response.body).to include('Search by collection title')
        expect(response.body).to include('Destination collection for new file ingests', 'value="Preview"')
      end
    end

    describe 'GET .../loads/collection_search' do
      let(:doc) do
        SolrDocument.new(id: 'neu-uuid-1', 'title_tsim' => ['Theses and Dissertations'])
      end

      it 'returns matching collections as JSON {value,label}' do
        allow(doc).to receive(:to_param).and_return('neu:abc123')
        results = instance_double(Blacklight::Solr::Response, documents: [doc])
        allow(ResourceSearch).to receive(:call)
          .with(hash_including(query: 'thes', types: %w[Collection])).and_return(results)

        get '/loaders/xml/loads/collection_search', params: { q: 'thes' }
        expect(response).to have_http_status(:ok)
        expect(response.parsed_body).to eq([{ 'value' => 'neu:abc123', 'label' => 'Theses and Dissertations' }])
      end

      # Every community has a "Theses & Dissertations" showcase, so the title
      # alone cannot tell them apart.
      it 'names the community a showcase belongs to' do
        showcase = SolrDocument.new(id: 'uuid-show', 'title_tsim' => ['Theses & Dissertations'], 'featured_bsi' => true,
                                    MembershipQuery::STRUCTURAL_FIELD => 'id-uuid-comm')
        allow(showcase).to receive(:to_param).and_return('show123')
        allow(ResourceSearch).to receive(:call)
          .and_return(instance_double(Blacklight::Solr::Response, documents: [showcase, doc]))
        allow(doc).to receive(:to_param).and_return('neu:abc123')
        allow(StructuralParents).to receive(:call).with(documents: [showcase])
                                                  .and_return('uuid-comm' => SolrDocument.new(id: 'uuid-comm', 'title_tsim' => ['College of Engineering']))

        get '/loaders/xml/loads/collection_search', params: { q: 'thes' }

        expect(response.parsed_body).to eq([
                                             { 'value' => 'show123',
                                               'label' => 'Theses & Dissertations · College of Engineering' },
                                             { 'value' => 'neu:abc123', 'label' => 'Theses and Dissertations' }
                                           ])
      end

      it 'fails soft to [] when Atlas/Solr is unreachable' do
        allow(ResourceSearch).to receive(:call).and_raise(Faraday::ConnectionFailed, 'down')
        get '/loaders/xml/loads/collection_search', params: { q: 'thes' }
        expect(response).to have_http_status(:ok)
        expect(response.parsed_body).to eq([])
      end
    end

    describe 'GET .../loads/:id while previewing' do
      let!(:load_report) do
        LoadReport.create!(loader: xml_loader, source_filename: 'metadata_existing_file.zip',
                           parent_collection_id: 'neu:c1', status: :previewing)
      end
      let(:preview) do
        XmlPreview::Result.new(
          structural_errors: [], mode: :update,
          first_row: XmlLoader::Manifest::Row.new(identifier: 'neu:test123', xml_path: 'rec.xml'),
          mods_xml: '<mods:mods/>', validation_errors: [],
          decorated_html: '<dl class="mods-display">Rendered title</dl>'
        )
      end

      let(:preview_file) { XmlPreviewFile::Result.new(thumbnail_src: 'https://iiif.example/p.jpg') }

      before do
        allow(XmlPreview).to receive(:call).and_return(preview)
        allow(XmlPreviewFile).to receive(:call).and_return(preview_file)
      end

      it 'renders the preview with a Confirm action, not the poll frame' do
        get "/loaders/xml/loads/#{load_report.id}"
        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Confirm')
        expect(response.body).to include('Metadata overwrite')
        expect(response.body).not_to include('data-controller="load-poll"')
      end

      it 'shows raw MODS beside the Atlas-rendered HTML (two-column)' do
        get "/loaders/xml/loads/#{load_report.id}"
        expect(response.body).to include('MODS XML')
        expect(response.body).to include('Display metadata')
        expect(response.body).to include('mods-display') # the decorated HTML, rendered html_safe
      end

      it 'shows the first row\'s picture opposite the overview' do
        get "/loaders/xml/loads/#{load_report.id}"
        figure = response.parsed_body.at_css('.load-report-overview__top figure.load-preview-file')
        expect(figure.at_css('img')['src']).to eq('https://iiif.example/p.jpg')
        expect(figure.text).to include('Current thumbnail of neu:test123')
      end

      # The XML editor's own Ace, read-only; the <pre> stays as the no-JS fallback.
      it 'shows the MODS in a read-only XML viewer, loaded from the preview bundle' do
        get "/loaders/xml/loads/#{load_report.id}"
        html = response.parsed_body
        expect(html.at_css('.xml-viewer[data-controller="xml-viewer"] pre[data-xml-viewer-target="source"]').text)
          .to eq('<mods:mods/>')
        expect(response.body).to include('preview_application')
        expect(html.at_css('meta[name="turbo-cache-control"]')['content']).to eq('no-cache')
      end
    end

    describe 'GET .../loads/:id after the preview refused it' do
      let!(:load_report) do
        LoadReport.create!(loader: xml_loader, source_filename: 'no_manifest.zip',
                           status: :failed, finished_at: Time.current)
      end

      before do
        allow(XmlPreview).to receive(:call).and_return(
          XmlPreview::Result.new(structural_errors: ['No manifest.xlsx was found in the uploaded archive.'],
                                 validation_errors: [])
        )
      end

      # The reason lives only in the preview, so the page keeps showing it,
      # marked Failed, with Discard but no Confirm.
      it 'shows the preview and its reason, marked Failed, with no Confirm' do
        get "/loaders/xml/loads/#{load_report.id}"

        expect(response.body).to include('No manifest.xlsx was found', 'Failed', 'Discard')
        expect(response.body).not_to include('Confirm &amp; run')
        expect(response.body).not_to include('data-controller="load-poll"')
      end
    end

    describe 'PATCH .../loads/:id/confirm' do
      let!(:load_report) do
        LoadReport.create!(loader: xml_loader, source_filename: 'metadata_existing_file.zip',
                           parent_collection_id: 'neu:c1', status: :previewing)
      end

      let(:open_preview) { instance_double(XmlPreview::Result, blocked?: false) }

      before { allow(XmlPreview).to receive(:call).and_return(open_preview) }

      it 'flips the report to pending and enqueues XmlUnzipJob' do
        patch confirm_loader_load_path(xml_loader, load_report)
        expect(load_report.reload).to be_pending
        expect(XmlUnzipJob).to have_received(:perform_later).with(load_report.id)
        expect(response).to redirect_to(loader_load_path(xml_loader, load_report))
      end

      it 'is a no-op when the report is not previewing' do
        load_report.update!(status: :completed)
        patch confirm_loader_load_path(xml_loader, load_report)
        expect(XmlUnzipJob).not_to have_received(:perform_later)
      end

      it 'refuses to run a preview that is blocked' do
        allow(XmlPreview).to receive(:call).and_return(instance_double(XmlPreview::Result, blocked?: true))
        patch confirm_loader_load_path(xml_loader, load_report)
        expect(load_report.reload).to be_previewing
        expect(XmlUnzipJob).not_to have_received(:perform_later)
      end
    end
  end
end
