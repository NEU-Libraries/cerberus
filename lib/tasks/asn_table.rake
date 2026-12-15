require 'rake/task'
require 'benchmark'

namespace :cerberus do
  namespace :asn_table do
    desc "Rebuild the local IP->ASN table in Redis from CAIDA and the RIR files (run daily)"
    task :refresh => :environment do
      rows = nil
      secs = Benchmark.realtime { rows = Cerberus::AsnTable.refresh! }
      msg = "[AsnTable] loaded #{rows} rows from #{$redis.hget(Cerberus::AsnTable::META, 'source')} in #{secs.round(1)} s"
      Rails.logger.warn(msg)
      puts msg
    end

    desc "Look up one address in the local table: rake cerberus:asn_table:lookup[1.2.3.4]"
    task :lookup, [:ip] => :environment do |_t, args|
      answer = Cerberus::AsnTable.lookup(args[:ip])
      puts answer.nil? ? "table unavailable (missing, Redis down, or not IPv4)" : (answer.empty? ? "no route in table" : answer)
      puts "table: #{$redis.hgetall(Cerberus::AsnTable::META).inspect}"
    end
  end
end
