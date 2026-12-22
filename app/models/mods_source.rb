# Read-only access to an object's MODS datastream without loading the
# full ActiveFedora object. ActiveFedora::Base.find fetches the object
# profile and a profile for every datastream before any content; this
# makes a single Fedora call for the mods datastream content.
#
# Content is normalised the same way ActiveFedora::OmDatastream does,
# so it matches what core_file.mods.content returns for a saved object.
#
# Also usable as a model for ModsDisplay's render_mods_display.
class ModsSource
  include ModsDisplay::ModelExtension

  mods_xml_source do |model|
    model.xml
  end

  attr_reader :pid

  def self.content(pid)
    new(pid).xml
  end

  def initialize(pid)
    @pid = pid
  end

  # Returns the MODS XML string, or nil if the object or datastream
  # does not exist.
  def xml
    return @xml if defined?(@xml)
    raw = ActiveFedora::Base.connection_for_pid(pid).datastream_dissemination(:pid => pid, :dsid => 'mods')
    @xml = Nokogiri::XML(raw).to_xml { |config| config.no_declaration }.strip
  rescue RestClient::ResourceNotFound
    @xml = nil
  end

  # Overrides the version from ModsDisplay::ModelExtension to parse once:
  # render_mods_display calls this twice per render.
  def mods_display_xml
    return @mods_display_xml if defined?(@mods_display_xml)
    @mods_display_xml = if xml.nil?
      nil
    else
      mods = Stanford::Mods::Record.new
      mods.from_str(xml, false)
      mods
    end
  end
end
