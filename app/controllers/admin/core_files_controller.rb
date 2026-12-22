require 'blacklight/catalog'
require 'blacklight_advanced_search'
require 'parslet'
require 'parsing_nesting/tree'

class Admin::CoreFilesController < AdminController

  include Blacklight::Catalog
  include Blacklight::Configurable # comply with BL 3.7
  include ActionView::Helpers::DateHelper
  # This is needed as of BL 3.7
  self.copy_blacklight_config_from(CatalogController)

  include BlacklightAdvancedSearch::ParseBasicQ
  include BlacklightAdvancedSearch::Controller
  include ModsDisplay::ControllerExtension
  include HandleHelper

  before_filter :authenticate_user!
  before_filter :verify_admin

  def index
    @page_title = "Administer Core Files"
  end

  def large_upload
  end

  def process_large_upload
    @core_file = ::CoreFile.new

    # collection id for new file
    collection = Collection.find(params[:collection_id])

    og_filename = params[:original_filename]
    extension = File.extname(og_filename).split(".").last.downcase

    # uid for tus upload, convert to isilon path
    uid = params[:url].split("/").last
    default_path = "/mnt/libraries/large-uploads/#{uid}"
    tmp_path = default_path + ".#{extension}"

    # need to mv file to new filename with correct extension
    FileUtils.mv(default_path, tmp_path)

    @core_file.tmp_path = tmp_path
    @core_file.title = og_filename.split(".")[0]

    # Find system user
    u = User.find_by_nuid("000000000")

    # set original filename from post
    @core_file.original_filename = og_filename
    @core_file.depositor = u.nuid
    @core_file.tag_as_in_progress
    @core_file.save!
    @core_file.reload

    @core_file.instantiate_appropriate_content_object(tmp_path, @core_file.original_filename)
    @core_file.set_parent(collection, u)
    @core_file.reload

    # If the content_object created is an ImageMasterFile, we want to read the image and store as session vars
    # the length of its longest side.  This is used to calculate the dimensions to allow for the small/med/large
    # sliders on the Provide Metadata page.
    if @core_file.canonical_class == "ImageMasterFile"
      session[:slider_max] = nil # Ensure we aren't using data from a prior upload
      session[:slider_max] = SliderMaxCalculator.compute(tmp_path)
    end

    # Create a handle
    @core_file.identifier = make_handle(@core_file.persistent_url)
    @core_file.save!

    # send user metadata page url, and have javascript send them on
    respond_to do |format|
      format.json { render json: { url: files_provide_metadata_path(@core_file.pid) } }
    end
  end

  # routed to /admin/files/:id
  def show
    @core_file = SolrDocument.new ActiveFedora::SolrService.query("id:\"#{params[:id]}\"").first
    @mods = Sanitize.clean(Kramdown::Document.new(render_mods_display(ModsSource.new(@core_file.pid))).to_html, :elements => ['sup', 'sub', 'dt', 'dd', 'br', 'a'], :attributes => {'a' => ['href']}).html_safe
    @thumbs = @core_file.thumbnail_list
    if @core_file.tombstone_reason
      flash.now[:alert] = "#{@core_file.tombstone_reason}"
    end
    @page_title = @core_file.title
  end

  def revive
    @core_file = CoreFile.find(params[:id])
    pid = @core_file.pid
    title = @core_file.title
    parent = Collection.find(@core_file.properties.parent_id[0])
    @core_file.revive
    if @core_file.revive
      redirect_to admin_files_path, notice: "The file #{ActionController::Base.helpers.link_to title, core_file_path(pid)} has been revived".html_safe
    else
      redirect_to admin_files_path, alert: "The core file '#{title}' could not be revived because the parent '#{ActionController::Base.helpers.link_to parent.title, admin_view_collection_path(parent.pid)}' is tombstoned.".html_safe
    end
  end

  def destroy
    @core_file = CoreFile.find(params[:id])
    pid = @core_file.pid

    if @core_file.destroy
      redirect_to admin_files_path, notice: "The file #{pid} has been deleted"
    else
      redirect_to admin_files_path, notice: "Something went wrong"
    end
  end

  def multi_delete
    cfs = params[:ids]
    cfs = cfs.split(',').map(&:strip)
    cf_count = cfs.length
    cfs.each do |cf|
      CoreFile.find(cf).destroy
    end
    redirect_to admin_files_path, notice: "#{cf_count} files have been deleted"
  end

  def get_core_files(type)
    filter_name = "limit_to_#{type}"
    @type = type.to_sym
    self.solr_search_params_logic += [filter_name.to_sym]
    (@response, @core_files) = get_search_results
    @count_for_files = @response.response['numFound']
    respond_to do |format|
      format.js {
        if @response.response['numFound'] == 0
          render js:"$('##{type} .core_files').replaceWith(\"<div class='core_files'>There are currently 0 #{type} files.</div>\");"
        else
          render "#{type.to_sym}"
        end
      }
    end
    self.solr_search_params_logic.delete(filter_name.to_sym)
  end

  def get_tombstoned
    get_core_files("tombstoned")
  end

  def get_in_progress
    get_core_files("in_progress")
  end

  def get_incomplete
    get_core_files("incomplete")
  end

  private

    def limit_to_tombstoned(solr_parameters, user_parameters)
      solr_parameters[:fq] ||= []
      solr_parameters[:fq] << "tombstoned_ssi:\"true\" AND active_fedora_model_ssi:\"CoreFile\""
      solr_parameters[:sort] = "tombstone_date_ssi desc"
    end
    def limit_to_in_progress(solr_parameters, user_parameters)
      solr_parameters[:fq] ||= []
      solr_parameters[:fq] << "in_progress_tesim:\"true\" AND active_fedora_model_ssi:\"CoreFile\""
      solr_parameters[:sort] = "system_modified_dtsi desc"
    end
    def limit_to_incomplete(solr_parameters, user_parameters)
      solr_parameters[:fq] ||= []
      solr_parameters[:fq] << "incomplete_tesim:\"true\" AND active_fedora_model_ssi:\"CoreFile\""
      solr_parameters[:sort] = "system_modified_dtsi desc"
    end

end
