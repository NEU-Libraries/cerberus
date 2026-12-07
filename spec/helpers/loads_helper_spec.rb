# frozen_string_literal: true

require 'rails_helper'

RSpec.describe LoadsHelper do
  describe '#report_ingest_order' do
    it 'puts IPTC failures, then warnings, ahead of the rest' do
      report = LoadReport.create!(source_filename: 'jpgs.zip')
      %w[c.jpg:completed a.jpg:completed_with_warnings b.jpg:failed d.jpg:completed_with_warnings].each do |pair|
        name, status = pair.split(':')
        report.iptc_ingests.create!(source_filename: name, status: status, idempotency_key: SecureRandom.uuid)
      end

      ordered = report.iptc_ingests.order(*helper.report_ingest_order(Loader.new(kind: :iptc)))

      expect(ordered.map(&:source_filename)).to eq(%w[b.jpg a.jpg d.jpg c.jpg])
    end

    let(:load_report) { LoadReport.create!(source_filename: 'pages.zip') }

    def page(item, sequence)
      MultipageIngest.create!(load_report: load_report, item_index: item, sequence: sequence,
                              source_filename: "#{item}-#{sequence}.tif", idempotency_key: SecureRandom.uuid)
    end

    # Pages of each Work stay together, and a structural-failure row (no item,
    # no page) leads rather than sinking to the bottom.
    it 'orders multipage rows by item, then page, with the unplaced row first' do
      [[1, 1], [0, 2], [0, 1], [1, 2]].each { |item, sequence| page(item, sequence) }
      failure = MultipageIngest.create!(load_report: load_report, source_filename: 'manifest.xlsx',
                                        status: :failed, idempotency_key: SecureRandom.uuid)

      ordered = load_report.multipage_ingests.order(*helper.report_ingest_order(Loader.new(kind: :multipage)))

      expect(ordered.map { |row| [row.item_index, row.sequence] })
        .to eq([[nil, nil], [0, 1], [0, 2], [1, 1], [1, 2]])
      expect(ordered.first).to eq(failure)
    end
  end

  describe '#report_status_filter' do
    it 'accepts a real status' do
      expect(helper.report_status_filter('completed_with_warnings')).to eq('completed_with_warnings')
    end

    it 'ignores a blank or unknown one' do
      expect([nil, '', 'bogus'].map { |param| helper.report_status_filter(param) }).to all(be_nil)
    end
  end

  describe '#loader_intake_description' do
    it 'describes an archive of tagged images for an IPTC loader' do
      expect(helper.loader_intake_description(Loader.new(kind: :iptc)))
        .to eq('an archive of IPTC-tagged JPEGs')
    end

    it 'describes a manifest with one MODS file per row for an XML loader' do
      expect(helper.loader_intake_description(Loader.new(kind: :xml)))
        .to eq('a manifest spreadsheet with a MODS file per row')
    end

    it 'describes ordered page images for a multipage loader' do
      expect(helper.loader_intake_description(Loader.new(kind: :multipage)))
        .to eq('a manifest spreadsheet with a MODS file and ordered page images per item')
    end
  end
  # The librarians asked for the collection's name, with its PID in brackets,
  # where the report showed only the PID.
  describe '#load_report_ran' do
    def ran(started, finished)
      cell = helper.load_report_ran(LoadReport.new(started_at: started, finished_at: finished))
      Capybara.string(cell.to_s).all('div').map(&:text)
    end

    let(:start) { Time.zone.local(2026, 12, 1, 23, 50) }

    it 'reads a run still going as from its start time' do
      expect(ran(start, nil)).to eq(['2026-12-01', 'from 23:50 EST'])
    end

    # A range that crossed midnight would read backwards as bare times.
    it 'names the finishing day on the date line when a run ends on a later day' do
      expect(ran(start, start + 30.minutes)).to eq(['2026-12-01 – 12-02', '23:50 – 00:20 EST'])
    end

    it 'names the finishing year too when a run crosses into a new year' do
      new_year = Time.zone.local(2026, 12, 31, 23, 50)
      expect(ran(new_year, new_year + 30.minutes)).to eq(['2026-12-31 – 2027-01-01', '23:50 – 00:20 EST'])
    end

    it 'reads a run that failed before it started as when it ended' do
      expect(ran(nil, start)).to eq(['2026-12-01', 'ended 23:50 EST'])
    end

    it 'shows a dash for a run that has not started' do
      expect(helper.load_report_ran(LoadReport.new)).to eq('—')
    end
  end

  describe '#load_destination' do
    before { Rails.cache.clear }

    it 'reads "Title (PID)", linked to the collection' do
      allow(AtlasRb::Collection).to receive(:find).with('931zdng').and_return(AtlasRb::Mash.new('title' => 'Sarah’s Test Collection'))

      html = helper.load_destination('931zdng')

      expect(html).to include('Sarah’s Test Collection (931zdng)', collection_path('931zdng'))
    end

    it 'falls back to the PID when the title cannot be read' do
      allow(AtlasRb::Collection).to receive(:find).and_raise(Faraday::ConnectionFailed, 'down')

      expect(helper.load_destination('931zdng')).to include('>931zdng<')
    end

    it 'renders a dash for a load with no destination' do
      expect(helper.load_destination(nil)).to eq('—')
    end
  end
end
