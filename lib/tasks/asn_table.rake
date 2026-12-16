require 'rake/task'
require 'benchmark'

namespace :cerberus do
  namespace :asn_table do
    desc "Rebuild the local IP->ASN table in Redis from CAIDA and the RIR files (run daily)"
    task :refresh => :environment do
      rows = nil
      secs = Benchmark.realtime { rows = Cerberus::AsnTable.refresh! }
      msg = if rows.nil?
        "[AsnTable] another refresh is running; skipped"
      else
        "[AsnTable] loaded #{rows} rows from #{$redis.hget(Cerberus::AsnTable::META, 'source')} in #{secs.round(1)} s"
      end
      Rails.logger.warn(msg)
      puts msg
    end

    # Runs every 15 minutes from config/schedule.rb. Production Redis keeps
    # nothing on disk, so a reboot drops the table until something reloads
    # it. The check runs without :environment, so the common case (table
    # present) costs one EXISTS and no Rails boot: the Rakefile has already
    # loaded config/application.rb, where Figaro sets REDIS_PASSWD.
    desc "Reload the local IP->ASN table if it is missing from Redis (run every 15 minutes)"
    task :ensure do
      require 'redis'
      require 'erb'
      require 'yaml'
      require File.expand_path('../../cerberus/asn_table', __FILE__)

      env = ENV["RAILS_ENV"] || "development"
      cfg = YAML.load(ERB.new(File.read(File.expand_path('../../../config/redis.yml', __FILE__))).result)[env]
      redis = Redis.new(host: cfg["host"], port: cfg["port"], password: ENV["REDIS_PASSWD"], timeout: 10.0)
      present = Cerberus::AsnTable.present?(redis)
      redis.quit

      unless present
        puts "[AsnTable] table missing from Redis; reloading"
        Rake::Task["cerberus:asn_table:refresh"].invoke
      end
    end

    desc "Look up one address in the local table: rake cerberus:asn_table:lookup[1.2.3.4]"
    task :lookup, [:ip] => :environment do |_t, args|
      answer = Cerberus::AsnTable.lookup(args[:ip])
      puts answer.nil? ? "table unavailable (missing, Redis down, or not IPv4)" : (answer.empty? ? "no route in table" : answer)
      puts "table: #{$redis.hgetall(Cerberus::AsnTable::META).inspect}"
    end
  end
end
