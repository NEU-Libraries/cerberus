# -*- encoding : utf-8 -*-
require 'builder'

# This module provides Mods export based on the document's semantic values
module Blacklight::Solr::Document::Mods
  def self.extended(document)
    # Register our exportable formats
    Blacklight::Solr::Document::Mods.register_export_formats( document )
  end

  def self.register_export_formats(document)
    document.will_export_as(:xml)
    document.will_export_as(:mods_xml, "text/xml")
  end

  def export_as_mods_xml
    ModsSource.content(self.pid).to_s
  end

  alias_method :export_as_xml, :export_as_mods_xml

end
