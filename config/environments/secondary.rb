Cerberus::Application.configure do
  # Settings specified here will take precedence over those in config/application.rb

  config.fedora_home = "/mnt/libraries/cerberusdata/newfedoradata/datastreamStore/"

  # In the development environment your application's code is reloaded on
  # every request. This slows down response time but is perfect for development
  # since you don't have to restart the web server when you make code changes.
  config.cache_classes = true

  # Log error messages when you accidentally call methods on nil.
  config.whiny_nils = false

  # Show full error reports and enable caching
  config.consider_all_requests_local       = false
  config.action_controller.perform_caching = true

  config.action_mailer.raise_delivery_errors = true

  # Print deprecation notices to the Rails logger
  config.active_support.deprecation = :notify

  # Only use best-standards-support built into browsers
  config.action_dispatch.best_standards_support = :builtin

  # Raise exception on mass assignment protection for Active Record models
  config.active_record.mass_assignment_sanitizer = :strict

  # Log the query plan for queries taking more than this (works
  # with SQLite, MySQL, and PostgreSQL)
  config.active_record.auto_explain_threshold_in_seconds = 0.5

  # Compress assets
  config.assets.compress = true

  # Serve static assets
  config.serve_static_assets = true
  config.static_cache_control = "public, max-age=315360000"

  # Expands the lines which load the assets
  config.assets.debug = false

  # Tell Mailer to use SMTP
  config.action_mailer.delivery_method = :smtp

  # Tell Mailer to use repositorydev as the default host
  config.action_mailer.default_url_options = { :host => "repository.library.northeastern.edu" }

  Rails.application.routes.default_url_options[:host] = "repository.library.northeastern.edu"
  Rails.application.routes.default_url_options[:protocol] = "https"

  # config.force_ssl = true

  config.cache_store = :redis_store, 'redis://nb9667.neu.edu:6379/0/cache', { password: ENV["REDIS_PASSWD"], expires_in: 1.week, timeout: 10.0, reconnect_attempts: 10, tcp_keepalive: 300 }

  config.lograge.enabled = true
  config.log_level = :warn

  config.action_mailer.delivery_method = :sendmail
  config.action_mailer.perform_deliveries = true
  config.action_mailer.raise_delivery_errors = true

  config.middleware.use ExceptionNotification::Rack,
    # IT's internal Nessus scanner; its probes flood the inbox with errors
    :ignore_if => lambda { |env, exception|
      (env['action_dispatch.remote_ip'] || env['REMOTE_ADDR']).to_s == "155.33.23.131"
    },
    :ignore_crawlers => %w{Googlebot bingbot},
    :email => {
      :email_prefix => "[DRS Production] ",
      :sender_address => %{"notifier" <digitalrepositoryservice@northeastern.edu>},
      :exception_recipients => ["d.cliff@northeastern.edu"]
    }

  #Google analytics tracking code
  #GA.tracker = "UA-4426028-12"
end
