# frozen_string_literal: true

# The breadcrumb trail across the loader pages: My Loaders, then a loader's
# history, then one of its reports or its upload form. See
# docs/people-and-routing.md ("The loader trail").
module LoaderBreadcrumbs
  extend ActiveSupport::Concern

  private

    # `match: :exclusive` keeps a crumb current under a query string, such as a
    # report's ?status= filter or the history's ?canceled=, and leaves it a link
    # on the pages below it.
    def my_loaders_breadcrumb
      breadcrumb 'My Loaders', loaders_path, match: :exclusive
    end

    def build_loader_breadcrumbs
      my_loaders_breadcrumb
      breadcrumb @loader.display_name, loader_loads_path(@loader), match: :exclusive
      if @load_report&.persisted?
        breadcrumb @load_report.source_filename, loader_load_path(@loader, @load_report), match: :exclusive
      elsif action_name.in?(%w[new create])
        breadcrumb 'New upload', new_loader_load_path(@loader), match: :exclusive
      end
    end
end
