# frozen_string_literal: true

module Cerberus
  # The registry table: the scrolling wrapper, the borderless table and its
  # header row. The block is the body rows. See docs/components.md.
  class RegistryTableComponent < ViewComponent::Base
    Column = Data.define(:label, :css_class, :hidden)

    renders_one :caption
    # Header cells written by hand, for a header that columns: cannot express.
    renders_one :head

    # @param columns [Array<String, Hash>] each header cell: its label, or a
    #   hash of label:, class: and hidden: (the label for screen readers only)
    # @param table_class [String, nil] extra classes on the table
    # @param wrapper_class [String, nil] extra classes on the scrolling wrapper
    # @param html [Hash] attributes for the table, such as an aria-label
    def initialize(columns: [], table_class: nil, wrapper_class: nil, html: {})
      @columns = columns.map { |column| to_column(column) }
      @table_class = table_class
      @wrapper_class = wrapper_class
      @html = html
      super()
    end

    attr_reader :columns

    def header?
      head? || columns.any?
    end

    def wrapper_classes
      ['table-responsive', @wrapper_class].compact.join(' ')
    end

    def table_attributes
      @html.merge(class: ['table table-borderless admin-registry-table', @table_class].compact.join(' '))
    end

    private

      def to_column(column)
        return Column.new(label: column, css_class: nil, hidden: false) if column.is_a?(String)

        Column.new(label: column.fetch(:label, ''), css_class: column[:class], hidden: column.fetch(:hidden, false))
      end
  end
end
