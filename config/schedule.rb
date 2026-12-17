# Use this file to easily define all of your cron jobs.
#
# It's helpful, but not entirely necessary to understand cron before proceeding.
# http://en.wikipedia.org/wiki/Cron

# Example:
#
# set :output, "/path/to/my/cron_log.log"
#
# every 2.hours do
#   command "/usr/bin/some_great_command"
#   runner "MyModel.some_method"
#   rake "some:great:rake:task"
# end
#
# every 4.days do
#   runner "AnotherModel.prune_old_records"
# end

every 1.day, at: '1:30am'  do
  runner "MetadataMailer.daily_alert_email.deliver!"
  runner "MetadataMailer.daily_nonfeatured_alert_email.deliver!"
  runner "XmlMailer.daily_alert_email.deliver!"
  runner "(Loaders::ItemReport.where('validity = TRUE AND modified = TRUE AND created_at > ?', DateTime.yesterday.beginning_of_day).count > 0) ? IptcMailer.iptc_alert.deliver! : nil"
  runner "ImpressionProcessingJob.new().run"
  runner "CacheWarmJob.new().run"
end

every :sunday, :at => '2:00am' do
  rake "-s sitemap:refresh"
end

every :sunday, :at => '4:00am' do
  runner "AggregatedStatisticsJob.new(nil).run"
end

# Local IP->ASN table for Rack::Attack (Cerberus::AsnTable). CAIDA publishes
# each day's prefix-to-AS file at about 12:17pm Eastern; an hour later picks
# it up. A failed run leaves the previous table in place.
every 1.day, :at => '1:17pm' do
  rake "-s cerberus:asn_table:refresh"
end

# Production Redis keeps nothing on disk, so a reboot drops the table. This
# reloads it within 15 minutes; when the table is there it does one EXISTS
# and exits without booting Rails.
every 15.minutes do
  rake "-s cerberus:asn_table:ensure"
end

# Load average history, one line a minute: time, then /proc/loadavg (1, 5
# and 15 minute load, running/total tasks, last pid). Nothing else records
# load over time on this host. whenever escapes the % signs for cron.
job_type :loadavg, 'cd :path && echo "$(date +%FT%T) $(cat /proc/loadavg)" >> log/$(date +%F)-loadavg.log'

every 1.minute do
  loadavg "record"
end

# Learn more: http://github.com/javan/whenever
