# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SentinelsHelper do
  describe '#sentinel_grant_rows' do
    it 'labels each saved grant from the registry, falling back to the raw id' do
      sentinel = Sentinel.new(work_access: { 'grants' => { 'read' => %w[g:arch], 'edit' => %w[g:gone] } })
      rows = helper.sentinel_grant_rows(sentinel, [['g:arch', 'Archives']])

      expect(rows.map { |row| [row.group_id, row.label, row.ability, row.revocable?] })
        .to eq([['g:arch', 'Archives', 'read', true], ['g:gone', 'g:gone', 'edit', true]])
    end

    it 'is empty without grants' do
      expect(helper.sentinel_grant_rows(nil, [])).to eq([])
    end
  end

  describe '#sentinel_apply_summary' do
    it 'names each part the sweep will change' do
      sentinel = Sentinel.new(work_access: { 'visibility' => 'private', 'grants' => { 'read' => %w[g:a], 'edit' => [] } })

      expect(helper.sentinel_apply_summary(sentinel)).to eq(
        ['Every work is made private.',
         "Every work's group grants are replaced with the 1 grant saved here.",
         "Every work's derivative access is set to the policy saved here."]
      )
    end

    it 'says outright when a replacement removes every group' do
      sentinel = Sentinel.new(derivatives_enabled: false, work_access: { 'grants' => { 'read' => [], 'edit' => [] } })
      expect(helper.sentinel_apply_summary(sentinel)).to eq(['Every group grant is removed from every work.'])
    end

    it 'is empty when every part is left alone' do
      expect(helper.sentinel_apply_summary(Sentinel.new(derivatives_enabled: false))).to eq([])
    end
  end

  describe '#sentinel_widens?' do
    it 'is true only for a public visibility' do
      expect(helper.sentinel_widens?(Sentinel.new(work_access: { 'visibility' => 'public' }))).to be(true)
      expect(helper.sentinel_widens?(Sentinel.new(work_access: { 'visibility' => 'private' }))).to be(false)
      expect(helper.sentinel_widens?(nil)).to be(false)
    end
  end
end
