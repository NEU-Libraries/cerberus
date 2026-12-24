require 'ipaddr'
require 'resolv'

# Legacy GeoLite Country database, preloaded into a frozen string. On Ruby 2.0
# the gem has no IO.pread, so without preload it seeks a file handle that every
# forked Passenger worker shares. nil where the file is missing (dev boxes).
GEOIP_COUNTRY_DB = "/usr/share/GeoIP/GeoIP.dat"
GEOIP_COUNTRY = File.exist?(GEOIP_COUNTRY_DB) ? GeoIP.new(GEOIP_COUNTRY_DB, preload: true) : nil

module Rack
  class Attack
    module StoreProxy
      class RedisStoreProxy < SimpleDelegator
        def self.handle?(store)
          true
        end
      end
    end
  end
end

class Rack::Attack::Request < ::Rack::Request
  DATASET_PATH = %r{\A/(downloads|files)/(neu:[A-Za-z0-9]+)\z}

  # True for a core file show page, or a /downloads request for one of its
  # content objects, when the core file is in the Datasets category. One or
  # two Solr hits on a miss; the verdict sits in Redis for a day after that.
  def dataset_request?
    return @dataset_request unless @dataset_request.nil?

    m = DATASET_PATH.match(path)
    return @dataset_request = false if m.nil?

    route, pid = m[1], m[2]

    # Cached as "yes"/"no" so a negative verdict is a non-nil cache hit.
    verdict = Rails.cache.fetch("dataset #{route} #{pid}", expires_in: 1.day) do
      core = pid
      if route == "downloads"
        doc = ActiveFedora::SolrService.query("id:\"#{pid}\"", fl: "is_part_of_ssim", rows: 1).first
        core = doc && Array(doc["is_part_of_ssim"]).first.to_s.split("/").last
      end

      if core.blank?
        "no"
      elsif ActiveFedora::SolrService.count("id:\"#{core}\" AND drs_category_ssim:\"Datasets\"") > 0
        "yes"
      else
        "no"
      end
    end

    @dataset_request = (verdict == "yes")
  rescue StandardError
    @dataset_request = false
  end

  def fullpath
    @fullpath ||= super
  end

  # Last PTR name from the local resolver on port 5053, e.g. "dns.google";
  # `host | tail -n1` also took the last. Callers only use include?, so the
  # dropped "domain name pointer" wording matters to no rule. Blank on
  # NXDOMAIN or timeout. ~0.4 ms vs ~24 ms for the shell pipeline on nb9667.
  def host_lookup
    @host_lookup ||= begin
      Resolv::DNS.open(nameserver_port: [['127.0.0.1', 5053]]) do |dns|
        dns.timeouts = 2
        dns.getresources(IPAddr.new(remote_ip).reverse, Resolv::DNS::Resource::IN::PTR).map { |r| r.name.to_s }.last.to_s
      end
    rescue StandardError, Resolv::ResolvTimeout
      ""
    end
  end

  # Cerberus::ForwardedHeaderGuard has already removed any X-Forwarded-For or
  # Client-IP the client wrote, so Rails' answer is the real client. Never
  # read HTTP_X_FORWARDED_FOR directly: it is whatever the client sent.
  def remote_ip
    @remote_ip ||= (env['action_dispatch.remote_ip'] || ip).to_s
  end

  # True when the PTR name is under google.com or googlebot.com AND that
  # name resolves back to this IP. A PTR record is set by whoever holds the
  # IP, so the name alone proves nothing; the forward lookup is Google's.
  def google_host?
    return @google_host unless @google_host.nil?

    name = host_lookup.to_s.downcase.chomp(".")
    return @google_host = false unless name =~ /\.(google|googlebot)\.com\z/

    @google_host = Resolv::DNS.open(nameserver_port: [['127.0.0.1', 5053]]) do |dns|
      dns.timeouts = 2
      dns.getaddresses(name).map(&:to_s).include?(remote_ip)
    end
  rescue StandardError, Resolv::ResolvTimeout
    @google_host = false
  end

  # Anthropic's published crawler addresses, from
  # https://claude.com/crawling/bots.json ("creationTime" 2026-12-08). The
  # list does not say which bot uses which address. Re-check it when Claude
  # fetches start failing: most entries are single Google Cloud hosts.
  CLAUDE_PREFIXES = %w[
    216.73.216.0/22 153.61.208.192/27
    34.162.230.222/32 34.162.244.71/32 34.162.191.81/32 34.162.86.102/32
    34.162.111.78/32 34.162.90.102/32 34.162.27.34/32 34.162.153.71/32
    34.152.124.140/32 34.153.21.190/32 34.186.252.4/32
    136.79.143.251/32 136.83.20.215/32
  ].map { |cidr| IPAddr.new(cidr) }.freeze

  # A page fetch that a person asked Claude for: the Claude-User agent from
  # one of Anthropic's addresses. The UA alone proves nothing. Not ClaudeBot
  # (training) or Claude-SearchBot, which robots.txt still turns away.
  def claude_user?
    return @claude_user unless @claude_user.nil?
    return @claude_user = false unless user_agent.to_s.downcase.include?("claude-user")
    ip = IPAddr.new(remote_ip)
    @claude_user = CLAUDE_PREFIXES.any? { |prefix| prefix.include?(ip) }
  rescue StandardError
    @claude_user = false
  end

  def fingerprint
    @fingerprint ||= Base64.strict_encode64("#{env["HTTP_ACCEPT"]} | #{env["HTTP_ACCEPT_ENCODING"]} | #{env["HTTP_ACCEPT_LANGUAGE"]} | #{env["HTTP_COOKIE"]}")
  end

  # Every name in the User-Agent, lowercased and without versions, e.g.
  # "Mozilla/5.0 (compatible; GPTBot/1.2)" gives mozilla, compatible, gptbot.
  def agent_names
    @agent_names ||= user_agent.to_s[0, 500].downcase.scan(/[a-z][a-z0-9_.-]*/).uniq
  end

  def reverse_ip
    @reverse_ip ||= IPAddr.new(remote_ip).send("_reverse")
  end

  # Origin ASN and registry in Team Cymru's layout, e.g.
  # "15169 | 8.8.8.0-8.8.8.255 | US | arin | 2023-12-28". Read from the local
  # table (Cerberus::AsnTable, refreshed daily) in well under a millisecond.
  # Only when the table can't be read does it ask Cymru over DNS. Blank when
  # neither knows the address.
  def dig
    @dig ||= begin
      local = Cerberus::AsnTable.lookup(remote_ip)
      local.nil? ? dig_dns : local
    end
  end

  # Cymru over DNS, via the local resolver on port 5053. Public resolvers
  # fail most of these lookups, so the timeout is short: a miss costs a
  # worker 0.5 s, not 2.
  def dig_dns
    begin
      Resolv::DNS.open(nameserver_port: [['127.0.0.1', 5053]]) do |dns|
        dns.timeouts = 0.5
        txt = dns.getresources("#{reverse_ip}.origin.asn.cymru.com", Resolv::DNS::Resource::IN::TXT).first
        txt ? txt.strings.join(" ").strip : ""
      end
    rescue StandardError, Resolv::ResolvTimeout
      ""
    end
  end

  def asn
    if !dig.blank?
      @asn ||= dig.split("|").first.to_s.strip
    end
  end

  def rir
    if !dig.blank?
      @rir ||= dig.split("|")[3].to_s.strip
    end
  end

  # Country name, matching the old `geoiplookup | awk -F', '` output: blank for
  # unknown IPs (the gem says "N/A") and for IPv6 (the v4 database can't answer).
  def region
    @region ||= begin
      if GEOIP_COUNTRY.nil? || remote_ip.include?(":")
        ""
      else
        name = GEOIP_COUNTRY.country(remote_ip).country_name.to_s
        name == "N/A" ? "" : name
      end
    rescue StandardError
      ""
    end
  end

  # The form ActionDispatch gives a session ID. Checked before the Redis
  # lookup because sessions are stored under the bare ID, beside keys such as
  # "rack_attack:unique_ips" that a client could name in its cookie.
  SID_FORMAT = /\A[0-9a-f]{32}\z/

  # True when the session cookie names a session this app issued. The cookie's
  # name alone proves nothing: any client can send one with a made-up value.
  def known_session?
    return @known_session unless @known_session.nil?
    sid = cookies["_cerberus_app_session"].to_s
    @known_session = !!(sid =~ SID_FORMAT) && !!$redis.exists(sid)
  end

  def original_method
    @original_method ||= env["rack.methodoverride.original_method"] || env['REQUEST_METHOD']
  end

  def asn_org
    @asn_org ||= AsnLookup.org(asn).to_s
  end

  def suspect_org?
    return @suspect_org unless @suspect_org.nil?
    @suspect_org = AsnLookup.suspect_asn?(asn)
  end

  # The multitenant CERES WordPress hosts (drs-toolkit-wp-plugin). Every CERES
  # site's visitors reach the DRS API from one of these addresses. Neither
  # asked for more than 50 results on 2026-12-15 or 2026-12-16 outside the
  # bot burst.
  CERES_HOSTS = %w[155.33.22.69 155.33.22.234].freeze
  # The plugin asks for 10, 20 or 50 results; only its timeline asks for more,
  # and it uses /api/v1/search/date/.
  CERES_MAX_PER_PAGE = 50

  # A plain or filtered API search from a CERES host asking for more than
  # the plugin ever does. Blacklight takes the page size from per_page or rows.
  def ceres_oversized_search?
    return @ceres_oversized_search unless @ceres_oversized_search.nil?
    @ceres_oversized_search = CERES_HOSTS.include?(remote_ip) &&
      path.start_with?("/api/v1/search/") && !path.start_with?("/api/v1/search/date/") &&
      %w[per_page rows].any? { |k| Array(self.GET[k]).map(&:to_i).max.to_i > CERES_MAX_PER_PAGE }
  rescue StandardError
    @ceres_oversized_search = false
  end
end

Rack::Attack.cache.store = ActiveSupport::Cache::RedisStore.new(:password => ENV["REDIS_PASSWD"], :host => 'nb9667.neu.edu', :port => 6379, :timeout => 10)

Rack::Attack.safelist("passenger localhost prestart") do |req|
  !req.remote_ip.blank? && (req.remote_ip.strip == "127.0.0.1")
end

Rack::Attack.safelist("challenge verify endpoint") do |req|
  req.path == "/challenge/verify"
end

Rack::Attack.safelist("129 range") do |request|
  IPAddr.new("129.10.0.0/16").include?(request.remote_ip)
end

# Except oversized API searches relayed by a CERES host, so that the
# "CERES oversized search" blocklist can see them. Nothing else from the host
# leaves the safelist: its requests carry no cookie, so the "challenged"
# throttle would otherwise answer every API call with the challenge page.
Rack::Attack.safelist("155 range") do |request|
  IPAddr.new("155.33.0.0/16").include?(request.remote_ip) && !request.ceres_oversized_search?
end

# A bot working a CERES exhibit (aproudpast) on 2026-12-16 14:30-15:12 sent
# the plugin's public get_browse action per_page=100 and 1000, which the
# plugin passes to the API unchecked. The host relayed them 5-10 at a time,
# each taking 40-120 s, and filled the Passenger pool. The plugin never asks
# for more than 50, so refuse the oversized ones outright.
Rack::Attack.blocklist("CERES oversized search") do |req|
  if req.ceres_oversized_search?
    File.write("#{Rails.root}/log/#{DateTime.now.strftime("%F")}-ceres-oversized.log", "#{req.fullpath} - #{Time.now}" + "\n", mode: 'a')
    true
  end
end

Rack::Attack.safelist("10 range") do |request|
  IPAddr.new("10.0.0.0/8").include?(request.remote_ip)
end

# No "shibsession" cookie safelist: any client can send a cookie with that
# name. A finished Shibboleth login calls sign_in, so "mark any devise user
# safe" below covers it, and the login flow itself is under /users/.

Rack::Attack.safelist("mark any devise user safe") do |request|
  !request.session["warden.user.user.key"].blank?
end

Rack::Attack.safelist("Datasets when load is low") do |req|
  req.region != "China" && (req.path.start_with?("/downloads/") || req.path.start_with?("/files/")) &&
    File.read("/proc/loadavg").split[2].to_f < 4 &&
    req.dataset_request?
end

Rack::Attack.safelist("KAUST") do |req|
  !req.asn.blank? && req.asn == "50999"
end

Rack::Attack.safelist("Wake Forest") do |req|
  !req.asn.blank? && req.asn == "40245"
end

Rack::Attack.safelist("Bielefeld University Library") do |req|
  !req.asn.blank? && req.asn == "680"
end

Rack::Attack.safelist("North West University SA") do |req|
  !req.asn.blank? && req.asn == "8094"
end

Rack::Attack.safelist("University of Cape Town") do |req|
  !req.asn.blank? && req.asn == "36982"
end

Rack::Attack.safelist("BPL") do |req|
  !req.remote_ip.blank? && %w[192.80.65.114 192.80.65.52 192.80.65.63 192.80.65.8].include?(req.remote_ip.strip)
end

# path, not fullpath: fullpath includes the query string, so
# "/files/neu:x/fulltext.pdf?robots.txt" used to match.
Rack::Attack.safelist("robots txt") do |req|
  req.path.end_with?("robots.txt")
end

Rack::Attack.safelist("homepage") do |req|
  req.fullpath == "/" && !req.user_agent.blank? && req.env["HTTP_ACCEPT"].to_s.include?("text/html") && !req.env["HTTP_ACCEPT_LANGUAGE"].blank?
end

# path, not fullpath: "?x=/users/" on any URL used to match.
Rack::Attack.safelist("logging in") do |req|
  req.path.start_with?("/users/")
end

Rack::Attack.safelist("Google Lighthouse") do |req|
  # User agent first, so the PTR lookup only runs for Lighthouse requests.
  (!req.user_agent.blank? && req.user_agent.downcase.include?("Chrome-Lighthouse".downcase)) && req.google_host?
end

# LevelAccess
Rack::Attack.safelist("LevelAccess") do |req|
  !req.remote_ip.blank? && (["3.18.149.121", "3.139.228.222", "13.59.58.104", "3.128.157.239", "3.133.26.95", "3.139.225.14", "52.188.49.109", "20.63.69.102"].include?(req.remote_ip.strip))
end

# Safelist from IPs in cache
# To add an IP: Rails.cache.write("safelist 1.2.3.4", true, expires_in: 2.days)
# To remove an IP: Rails.cache.delete("safelist 1.2.3.4")
Rack::Attack.safelist("safelist IP") do |req|
  Rails.cache.read("safelist #{req.remote_ip}")
end

BLACKLIGHT_BAN_MEMO = {}
BLACKLIGHT_BAN_MEMO_TTL = 60

Rack::Attack.blocklist('blacklight window') do |req|
  path = req.fullpath

  if path.include?("&f") || path.include?("?f") || path.include?("creator") || path.include?("rss")
    fp  = req.fingerprint
    now = Time.now.to_f

    if BLACKLIGHT_BAN_MEMO[fp].to_f > now
      true
    else
      banned = Rack::Attack::Allow2Ban.filter(fp, maxretry: 10, findtime: 10, bantime: 7200) { true }
      if banned
        BLACKLIGHT_BAN_MEMO.clear if BLACKLIGHT_BAN_MEMO.size > 5_000
        BLACKLIGHT_BAN_MEMO[fp] = now + BLACKLIGHT_BAN_MEMO_TTL
      end
      banned
    end
  end
end

Rack::Attack.blocklist("Bot Wave") do |req|
  req.referrer.blank? && req.env["HTTP_COOKIE"].blank? && (req.env["HTTP_ACCEPT"] == "*/*") && (req.user_agent.blank? || !req.user_agent.downcase.include?("bot".downcase)) && !req.claude_user?
end

Rack::Attack.blocklist("Peerdist") do |req|
  !req.env["HTTP_ACCEPT_ENCODING"].blank? && req.env["HTTP_ACCEPT_ENCODING"].downcase.include?("peerdist")
end

Rack::Attack.blocklist("Brazil wave") do |req|
  if (req.user_agent.blank?) || (!req.user_agent.blank? && !req.user_agent.downcase.include?("bot".downcase))
    (req.env["HTTP_ACCEPT_LANGUAGE"].blank?) && (req.region == "Brazil" || req.region.blank?)
  end
end

Rack::Attack.blocklist("Vietnam wave") do |req|
  if (req.user_agent.blank?) || (!req.user_agent.blank? && !req.user_agent.downcase.include?("bot".downcase))
    (req.env["HTTP_ACCEPT_LANGUAGE"].blank?) && (req.region == "Vietnam" || req.region.blank?)
  end
end

Rack::Attack.blocklist("Argentina wave") do |req|
  if (req.user_agent.blank?) || (!req.user_agent.blank? && !req.user_agent.downcase.include?("bot".downcase))
    (req.env["HTTP_ACCEPT_LANGUAGE"].blank?) && (req.region == "Argentina" || req.region.blank?)
  end
end

Rack::Attack.blocklist("Mexico wave") do |req|
  if (req.user_agent.blank?) || (!req.user_agent.blank? && !req.user_agent.downcase.include?("bot".downcase))
    (req.env["HTTP_ACCEPT_LANGUAGE"].blank?) && (req.region == "Mexico" || req.region.blank?)
  end
end

Rack::Attack.blocklist("Agent Liers") do |request|
  request.env["HTTP_ACCEPT"].blank? && request.env["HTTP_ACCEPT_LANGUAGE"].blank? && request.env["HTTP_COOKIE"].blank? && (request.user_agent.blank? || !request.user_agent.downcase.include?("bot".downcase)) && !request.claude_user?
end

Rack::Attack.blocklist("lang print") do |req|
  if (!req.user_agent.blank? && !req.user_agent.downcase.include?("bot".downcase))
    (req.env["HTTP_ACCEPT_LANGUAGE"].blank?) && (req.fingerprint == "Ki8qIHwgZ3ppcCwgZGVmbGF0ZSwgYnIgfCAgfCA=")
  end
end

Rack::Attack.blocklist('One hit wonders') do |req|
  req.referrer.blank? && req.env["HTTP_COOKIE"].blank? && (req.env["HTTP_ACCEPT_LANGUAGE"] == "en") && ((req.fullpath.include? "f%5B") || (req.region != "United States"))
end

Rack::Attack.blocklist('sec fetch extended') do |req|
  if (!req.user_agent.blank? && !req.user_agent.downcase.include?("bot".downcase))
    req.env["HTTP_SEC_FETCH_SITE"].blank? && req.referrer.blank? && (req.region != "United States")
  end
end

Rack::Attack.blocklist('ShapBot') do |req|
  !req.user_agent.blank? && req.user_agent.downcase.include?("ShapBot".downcase)
end

Rack::Attack.blocklist('Yandex UA') do |req|
  !req.user_agent.blank? && req.user_agent.downcase.include?("Yandex".downcase)
end

Rack::Attack.blocklist('ImagesiftBot') do |req|
  !req.user_agent.blank? && req.user_agent.downcase.include?("ImagesiftBot".downcase)
end

Rack::Attack.blocklist('Siteimprove') do |req|
  !req.user_agent.blank? && req.user_agent.downcase.include?("Siteimprove".downcase)
end

Rack::Attack.blocklist('MegaIndex') do |req|
  !req.user_agent.blank? && req.user_agent.downcase.include?("MegaIndex".downcase)
end

Rack::Attack.blocklist('Python') do |req|
  !req.user_agent.blank? && req.user_agent.downcase.include?("Python".downcase)
end

Rack::Attack.blocklist('sqlmap') do |req|
  !req.user_agent.blank? && req.user_agent.downcase.include?("sqlmap".downcase)
end

Rack::Attack.blocklist('turnitinbot') do |req|
  !req.user_agent.blank? && req.user_agent.downcase.include?("turnitinbot".downcase)
end

Rack::Attack.blocklist('Amazonbot') do |req|
  !req.user_agent.blank? && req.user_agent.downcase.include?("Amazonbot".downcase)
end

Rack::Attack.blocklist('AsyncHttpClient') do |req|
  !req.user_agent.blank? && req.user_agent.downcase.include?("Custom-AsyncHttpClient".downcase)
end

Rack::Attack.blocklist('openai') do |req|
  !req.user_agent.blank? && req.user_agent.downcase.include?("openai".downcase)
end

Rack::Attack.blocklist('lightpanda') do |req|
  (!req.env["HTTP_SEC_CH_UA"].blank? && req.env["HTTP_SEC_CH_UA"].downcase.include?("lightpanda")) || (!req.user_agent.blank? && req.user_agent.downcase.include?("lightpanda"))
end

Rack::Attack.blocklist("progressive throttle to block") do |req|
  if (!req.user_agent.blank? && !req.user_agent.downcase.include?("bot".downcase) && req.env["HTTP_SEC_FETCH_SITE"].blank?)
    if File.read("/proc/loadavg").split[1].to_f > 1
      !req.env["HTTP_COOKIE"].blank? && req.env["HTTP_COOKIE"].include?("cerberus_throttled")
    end
  end
end

# Rack::Attack.blocklist("block shared banned cookie") do |req|
#   !req.env["HTTP_COOKIE"].blank? && req.env["HTTP_COOKIE"].include?("cerberus_blocked")
# end

Rack::Attack.blocklist("CN Block") do |req|
  if File.read("/proc/loadavg").split[0].to_f > 4
    if !req.env["HTTP_ACCEPT_LANGUAGE"].blank?
      req.env["HTTP_ACCEPT_LANGUAGE"].include?("zh-CN")
    end
  end
end

Rack::Attack.blocklist("blacklight") do |req|
  if (!req.user_agent.blank? && !req.user_agent.downcase.include?("bot".downcase))
    if (File.read("/proc/loadavg").split[0].to_f > 5) || ((req.session_options[:id].blank? && req.referrer.blank? && req.env["HTTP_COOKIE"].blank?) || req.env["HTTP_SEC_FETCH_SITE"].blank?)
      (req.fullpath.include?("&f") || req.fullpath.include?("?f") || req.fullpath.include?("creator") || req.fullpath.include?("rss"))
    end
  end
end

Rack::Attack.blocklist("range fraud") do |request|
  if request.user_agent.blank? || !request.user_agent.downcase.include?("bot".downcase)
    if request.fullpath.include?("fulltext.pdf")
      !request.env["HTTP_RANGE"].blank? && request.env["HTTP_SEC_FETCH_SITE"].blank? && request.region != "United States"
    end
  end
end

Rack::Attack.blocklist("china region block") do |req|
  if File.read("/proc/loadavg").split[0].to_f > 2
    req.region == "China"
  end
end

# faculty_and_staff
Rack::Attack.blocklist("fac staff protection") do |req|
  if req.env["HTTP_ACCEPT_LANGUAGE"].blank? || req.env["HTTP_COOKIE"].blank?
    req.fullpath.include?("/faculty_and_staff")
  end
end

# Block attacks from IPs in cache
# To add an IP: Rails.cache.write("block 1.2.3.4", true, expires_in: 2.days)
# To remove an IP: Rails.cache.delete("block 1.2.3.4")
Rack::Attack.blocklist("block IP") do |req|
  Rails.cache.read("block #{req.remote_ip}")
end

# Turnstile passes per /24: once 10 IPs from a /24 have passed in 6 hours,
# refuse IPs from it that haven't passed. See Cerberus::PrefixPassLimit.
# Read-only and judged per request, so nothing is banned: the block lifts by
# itself as passes age out. Refused readers get the throttle page (see
# blocklisted_response), which links to the Shibboleth login.
Rack::Attack.blocklist("busy prefix") do |req|
  Cerberus::PrefixPassLimit.refuse?(req.remote_ip)
end

# Block by fingerprint in cache
# To add an IP: Rails.cache.write("block fingerprint ZZwgZ3ppcCB8ICB8IA==", true, expires_in: 2.days)
# To remove an IP: Rails.cache.delete("block fingerprint ZZwgZ3ppcCB8ICB8IA==")
Rack::Attack.blocklist("block fingerprint") do |req|
  Rails.cache.read("block fingerprint #{req.fingerprint}")
end

# Block by a name in the user agent, in cache. The name is lowercase, whole and
# without its version: "gptbot" blocks "GPTBot/1.2" but not "OtherGPTBot/1.0".
# Never add a name browsers send, such as mozilla, chrome or safari.
# See log/<date>-bot-agents.log for the names in use.
# To add a name: Rails.cache.write("block agent gptbot", true, expires_in: 2.days)
# To remove a name: Rails.cache.delete("block agent gptbot")
Rack::Attack.blocklist("block agent") do |req|
  keys = req.agent_names.map { |name| "block agent #{name}" }
  keys.any? && Rails.cache.read_multi(*keys).values.any?
end

# Block clients that send _cerberus_app_session more than once.
# The session cookie is host-only with path=/, so a real browser replaces it
# rather than keeping two. Two values means a scraper merging cookie jars.
Rack::Attack.blocklist("duplicate session cookie") do |req|
  cookie = req.env["HTTP_COOKIE"]
  if !cookie.blank? && cookie.scan(/(?:\A|;)\s*_cerberus_app_session=/).length > 1
    File.write("#{Rails.root}/log/#{DateTime.now.strftime("%F")}-duplicate-session.log", "#{req.remote_ip} - #{req.asn} - #{req.asn_org} - #{req.path} - #{req.fingerprint} - #{Time.now}" + "\n", mode: 'a')
    true
  end
end

# Block sessions that fetch record pages but never render them.
# A browser showing /files/:id fetches its thumbnail; an HTML-only client does
# not. Any thumbnail fetch marks the session as rendering and exempts it.
# HTML_ONLY_MAX_PAGES - record pages a session may fetch with no thumbnail
# HTML_ONLY_WINDOW    - how long the page tally and the rendered mark last
HTML_ONLY_MAX_PAGES = 8
HTML_ONLY_WINDOW = 1.day

Rack::Attack.blocklist("html only session") do |req|
  begin
    sid = req.cookies["_cerberus_app_session"]
    if !sid.blank? && (req.user_agent.blank? || !req.user_agent.downcase.include?("bot"))
      rendered_key = "rack_attack:session_rendered:#{sid}"
      pages_key = "rack_attack:session_pages:#{sid}"

      if req.fullpath.include?("datastream_id=thumbnail")
        $redis.setex(rendered_key, HTML_ONLY_WINDOW.to_i, "1")
        $redis.del(pages_key)
        false
      elsif req.get? && req.path =~ %r{\A/files/[^/]+\z} && !$redis.exists(rendered_key)
        pages = $redis.incr(pages_key)
        $redis.expire(pages_key, HTML_ONLY_WINDOW.to_i) if pages == 1

        if pages > HTML_ONLY_MAX_PAGES
          File.write("#{Rails.root}/log/#{DateTime.now.strftime("%F")}-html-only-session.log", "#{req.remote_ip} - #{req.asn} - #{req.asn_org} - #{req.path} - #{sid} - #{pages} - #{Time.now}" + "\n", mode: 'a')
          # Also block the IP as we're seeing rety mechanics from the same IP with different sessions.
          Rails.cache.write("block #{req.remote_ip}", true)
          true
        end
      end
    end
  rescue => e
    # Never block on our own Redis failure.
    Rails.logger.warn("[rack_attack] html only session check failed: #{e.class}: #{e.message}")
    false
  end
end

# Profile session minting. Logs only the first request seen for each session,
# so a bot minting a fresh session per worker shows up as many lines per IP.
# The fingerprint here leaves out the cookie so one client's sessions group.
# ASN is resolved offline from the log to avoid a dig shell-out per session.
Rack::Attack.track("session first use") do |req|
  begin
    sid = req.cookies["_cerberus_app_session"]
    if req.get? && !sid.blank?
      if $redis.set("rack_attack:sid_first:#{sid}", "1", nx: true, ex: HTML_ONLY_WINDOW.to_i)
        ua_print = Base64.strict_encode64("#{req.user_agent} | #{req.env["HTTP_ACCEPT"]} | #{req.env["HTTP_ACCEPT_ENCODING"]} | #{req.env["HTTP_ACCEPT_LANGUAGE"]}")
        File.write("#{Rails.root}/log/#{DateTime.now.strftime("%F")}-session-first-use.log", "#{req.remote_ip} - #{sid} - #{req.path} - #{req.referrer} - #{ua_print} - #{Time.now}" + "\n", mode: 'a')
      end
    end
  rescue => e
    Rails.logger.warn("[rack_attack] session first use check failed: #{e.class}: #{e.message}")
  end
  false
end

# Log requests whose user agent says "bot", since most rules skip them. Only
# those that get through: Rack::Attack stops at a safelist, block or throttle
# before it reaches a track. Never blocks. The user agent comes last, so:
#   awk -F' - ' '{print $4}' log/<date>-bot-agents.log | sort | uniq -c | sort -rn
Rack::Attack.track("bot agents") do |req|
  begin
    if req.user_agent.to_s.downcase.include?("bot")
      File.write("#{Rails.root}/log/#{DateTime.now.strftime("%F")}-bot-agents.log", "#{req.remote_ip} - #{req.path} - #{Time.now.iso8601} - #{req.user_agent[0, 300]}" + "\n", mode: 'a')
    end
  rescue => e
    Rails.logger.warn("[rack_attack] bot agents log failed: #{e.class}: #{e.message}")
  end
  false
end

Rack::Attack.blocklist("asn mismatch") do |req|
  req.asn == "22773" && !req.asn_org.include?("Cox")
end

Rack::Attack.blocklist("Alibaba datacenter") do |req|
  !req.asn.blank? && req.asn == "45102"
end

Rack::Attack.blocklist("Bite Lietuva") do |req|
  !req.asn.blank? && req.asn == "210906"
end

Rack::Attack.blocklist("GTT") do |req|
  !req.asn.blank? && ["3257", "212238"].include?(req.asn)
end

Rack::Attack.blocklist("Assorted Scrapers") do |req|
  !req.asn.blank? && ["132817", "396356", "7979", "62874", "134351"].include?(req.asn)
end

Rack::Attack.blocklist("Google Cloud") do |req|
  if (req.user_agent.blank?) || (!req.user_agent.blank? && !req.user_agent.downcase.include?("bot".downcase))
    !req.asn.blank? && req.asn == "396982" && !req.claude_user?
  end
end

Rack::Attack.blocklist("Digital Ocean") do |req|
  !req.asn.blank? && req.asn == "14061"
end

Rack::Attack.blocklist("Oracle") do |req|
  !req.asn.blank? && req.asn == "31898"
end

Rack::Attack.blocklist("LonConnect") do |req|
  !req.asn.blank? && req.asn == "212286"
end

Rack::Attack.blocklist("Azure") do |req|
  if (req.user_agent.blank?) || (!req.user_agent.blank? && !req.user_agent.downcase.include?("bot".downcase))
    !req.asn.blank? && req.asn == "8075"
  end
end

Rack::Attack.blocklist("Yandex") do |req|
  !req.asn.blank? && req.asn == "13238"
end

Rack::Attack.blocklist("BytePlus") do |req|
  !req.asn.blank? && req.asn == "150436"
end

Rack::Attack.blocklist("Zenlayer") do |req|
  !req.asn.blank? && req.asn == "21859"
end

# Hosting companies carrying the download farm through leased blocks: FDCservers
# (AS30058; 189.81.70/23 and 189.81.234/23 registered LT in 2025, 195.40.x GB)
# and Free Pro (AS30781; 153.79.112/20, 31.98.0/19). While the local ASN table
# was live (2026-12-15 16:08 to 2026-12-16 05:55) they sent 563 challenged
# IPs, 127 passed Turnstile and 67 were served downloads.
Rack::Attack.blocklist("hosting proxy pools") do |req|
  !req.asn.blank? && ["30058", "30781"].include?(req.asn)
end

Rack::Attack.blocklist("Viet") do |req|
  !req.asn.blank? && req.asn == "45899"
end

Rack::Attack.blocklist("Huawei ASN") do |req|
  !req.asn.blank? && ["136907", "55990", "151610"].include?(req.asn)
end

Rack::Attack.blocklist("zh-CN head bot") do |req|
  !req.asn.blank? && ["54994", "18004"].include?(req.asn)
end

Rack::Attack.blocklist("AllStream") do |req|
  req.host_lookup.include?("datacenter")
end

Rack::Attack.blocklist("proxy host") do |req|
  if !req.user_agent.blank? && !req.user_agent.downcase.include?("bot".downcase)
    req.host_lookup.include?("proxy")
  end
end

Rack::Attack.blocklist("PDF Bots") do |req|
  !req.asn.blank? && ["207990", "263740", "52393", "9009", "36352", "401152", "203020", "20473"].include?(req.asn)
end

Rack::Attack.blocklist("Huawei datacenter") do |req|
  req.host_lookup.include?("compute.hwclouds")
end

Rack::Attack.blocklist("qwant") do |req|
  req.host_lookup.include?("qwant")
end

Rack::Attack.blocklist("Amazon") do |req|
  req.host_lookup.include?("amazon")
end

Rack::Attack.blocklist("Hetzner") do |req|
  req.host_lookup.include?("clients.your-server.de")
end

# Leased IP space announced by US ISPs (RCN, Cox, Frontier) whose PTR names
# show the real operator: an IP broker (aceips.com) or the old MegaPath
# family (Global Capacity, Covad, DSL.net). In copy3.log (2026-12-14) 416 such
# IPs sent facet searches and downloads only, all with one Accept-Language.
# Matched on the name's end so a longer domain containing these cannot match.
LEASED_PTR_DOMAINS = %w[aceips.com globalcapacity.com megapath.net covad.net dsl.net]

Rack::Attack.blocklist("leased PTR") do |req|
  name = req.host_lookup.to_s.downcase.chomp(".")
  if LEASED_PTR_DOMAINS.any? { |d| name.end_with?(".#{d}") }
    File.write("#{Rails.root}/log/#{DateTime.now.strftime("%F")}-leased-ptr.log", "#{req.remote_ip} - #{req.asn} - #{name} - #{req.path} - #{Time.now}" + "\n", mode: 'a')
    true
  end
end

Rack::Attack.blocklist("CN Azure") do |req|
  if !req.asn.blank? && (req.asn == "8075")
    if !req.env["HTTP_ACCEPT_LANGUAGE"].blank?
      req.env["HTTP_ACCEPT_LANGUAGE"].include?("zh-CN")
    end
  end
end

Rack::Attack.blocklist("suspect hosting/proxy ASN orgs") do |req|
  req.suspect_org?
end

# Major US residential ISPs. Their own customers sit on ARIN space; a prefix
# from another registry routed through them is leased space, usually an "ISP
# proxy" pool dressed up as home broadband, which suspect_org? misses because
# the org name is the ISP's. On 2026-12-09, 1,904 of 6,837 Turnstile passers
# were RIPE space behind these ASNs (RCN 1,666, Comcast 228, Cox 10); every
# block whois checked was leased. Names checked against asn.cymru.com 2026-12-09.
# A blanket registry block (the old "afrinic" rule) caught real users; this
# only fires on the mismatch. IPv6 gets no Cymru answer here, so it never fires.
require 'set'
US_MAJOR_ISP_ASNS = Set.new(%w[
  6079
  7922 7015 7016 7725 13367 20214 21508 22909 33287 33489 33490 33491
  33650 33651 33652 33653 33654 33655 33656 33657 33658 33659
  33660 33661 33662 33663 33664 33665 33666 33667 33668
  20115 11427 10796 11351 12271 20001 33363 7843 11426 10838 11955
  22773
  7018 6389 7132 20057
  701 6167 22394
  6128 19108
  209 22561
  5650
  21928
  30036
]).freeze

Rack::Attack.blocklist("US ISP non-ARIN space") do |req|
  if !req.asn.blank? && US_MAJOR_ISP_ASNS.include?(req.asn) && !req.rir.blank? && req.rir != "arin"
    File.write("#{Rails.root}/log/#{DateTime.now.strftime("%F")}-rir-mismatch.log", "#{req.remote_ip} - #{req.asn} - #{req.rir} - #{req.path} - #{req.fingerprint} - #{Time.now}" + "\n", mode: 'a')
    true
  end
end

# Block by ASN in cache
# To add an IP: Rails.cache.write("block asn 45102", true, expires_in: 2.days)
# To remove an IP: Rails.cache.delete("block asn 45102")
Rack::Attack.blocklist("block asn") do |req|
  Rails.cache.read("block asn #{req.asn}")
end

# dl throttle by signature and blanks
Rack::Attack.throttle("download scraper blank wave", limit: 1, period: 10) do |request|
  if request.referrer.blank? && request.env["HTTP_COOKIE"].blank?
    if request.user_agent.blank? || !request.user_agent.downcase.include?("bot".downcase)
      if request.fullpath.include?("fulltext.pdf") || request.fullpath.include?("datastream_id=content")
        if request.session_options[:id].blank? && request.env["HTTP_RANGE"].blank?
          # File.write("#{Rails.root}/log/download_blanks.log", "#{request.remote_ip} - #{request.fingerprint} - #{request.path} - #{Time.now}" + "\n", mode: 'a')

          request.fingerprint
        end
      end
    end
  end
end

Rack::Attack.throttle("pdf scraper mini wave", limit: 1, period: 3) do |request|
  if request.referrer.blank? && request.env["HTTP_COOKIE"].blank?
    if request.user_agent.blank? || !request.user_agent.downcase.include?("bot".downcase)
      if request.fullpath.include?("fulltext.pdf")
        if request.env["HTTP_RANGE"].blank?
          request.fullpath
        end
      end
    end
  end
end

Rack::Attack.throttle("content scraper mini wave", limit: 1, period: 5) do |request|
  if request.env["HTTP_COOKIE"].blank? && (request.region != "United States")
    if request.user_agent.blank? || !request.user_agent.downcase.include?("bot".downcase)
      if request.fullpath.end_with?("datastream_id=content")
        if request.env["HTTP_RANGE"].blank?
          "#{request.fullpath} #{request.fingerprint}"
        end
      end
    end
  end
end

Rack::Attack.throttle("CN Scrapers", limit: 1, period: 10) do |request|
  if File.read("/proc/loadavg").split[1].to_f > 2
    result = false
    if !request.env["HTTP_ACCEPT_LANGUAGE"].blank?
      raw_langs = request.env["HTTP_ACCEPT_LANGUAGE"]
      langs = raw_langs.to_s.split(",").map do |lang|
        l, q = lang.split(";q=")
        [l, (q || '1').to_f]
      end
      langs.each do |l|
        if l[0].downcase == "zh-cn"
          result = true
        end
      end
    end
    result
  end
end

# Bring back region throttle
Rack::Attack.throttle("requests by region - china", limit: 1, period: 10) do |request|
  if File.read("/proc/loadavg").split[1].to_f > 2
    request.region == "China"
  end
end

Rack::Attack.throttle("requests for pdf", limit: 2, period: 1) do |request|
  if File.read("/proc/loadavg").split[0].to_f > 2
    if request.user_agent.blank? || !request.user_agent.downcase.include?("bot".downcase)
      if request.fullpath.include?("fulltext.pdf")
        if request.env["HTTP_RANGE"].blank?
          request.fingerprint
        end
      end
    end
  end
end

Rack::Attack.throttle("likely bot", limit: 1, period: 10) do |req|
  if req.env["HTTP_ACCEPT_LANGUAGE"].blank? && !req.user_agent.blank? && !req.user_agent.downcase.include?("bot".downcase) && !req.claude_user?
    if !(req.fullpath.include? "/api/") && !(req.fullpath.include? "/oai")
      # log to file
      # File.write("#{Rails.root}/log/likely_bot.log", "#{req.remote_ip} - #{req.fingerprint} - #{req.user_agent} - #{Time.now}" + "\n", mode: 'a')

      req.fingerprint
    end
  end
end

# Claude-User skips the challenge and the "likely bot" throttle, so it gets a
# cap of its own instead of a safelist. One key for every Anthropic address:
# Claude spreads its fetches over many IPs, so a per-IP limit caps nothing.
# Load shedding and the PDF and download throttles still apply.
Rack::Attack.throttle("Claude-User", limit: 1, period: 2) do |req|
  "anthropic" if req.claude_user?
end

# Throttle attempts for a given octet to 1 reqs/10 seconds
Rack::Attack.throttle('load shedding', limit: 1, period: 10) do |req|
  # if cpu usage is approaching 4 on the 5 min avg...
  if File.read("/proc/loadavg").split[1].to_f > 3
    if !req.remote_ip.blank?
      if File.read("/proc/loadavg").split[1].to_f > 3.5
        # everyone out of the boat, no exceptions
        # log to file
        # File.write("#{Rails.root}/log/heavy_load_shedding.log", "#{req.remote_ip} - #{req.fingerprint} - #{req.path} - #{Time.now}" + "\n", mode: 'a')
        # switching to fingerprint for better effectiveness on deep IP pools at the higher cpu usage
        req.fingerprint
      else
        # if url isnt frontpage, login related, assets, thumbs, API, throttle static response, or wowza...
        if (req.fullpath != "/" &&
            !(req.fullpath.include? "/users/") &&
            !(req.fullpath.include? "/assets/") &&
            !(req.fullpath.include? "thumbnail_") &&
            !(req.fullpath.include? "/wowza/") &&
            !(req.fullpath.include? "/429") &&
            !(req.fullpath.include? "/api/"))

          # host_result = req.host_lookup

          # log to file
          File.write("#{Rails.root}/log/load_shedding.log", "#{req.remote_ip} - #{req.fingerprint} - #{req.path} - #{Time.now}" + "\n", mode: 'a')

          # ip address first octect discriminator
          req.remote_ip.split(".").first
        end
      end
    end
  end
end

Rack::Attack.throttle("challenged", limit: 0, period: 60) do |req|
  seen    = $redis.zscore("rack_attack:unique_ips", req.remote_ip)
  passed  = $redis.get("rack_attack:challenge_passed:#{req.remote_ip}")

  facet = req.fullpath.include?("&f") || req.fullpath.include?("?f") || req.fullpath.include?("creator") || req.fullpath.include?("rss")

  # Always record the visit
  now = Time.now
  $redis.zadd("rack_attack:unique_ips", now.to_f, req.remote_ip)
  $redis.zremrangebyscore("rack_attack:unique_ips", "-inf", (now - 86_400).to_f) ; nil # avoid return contamination

  if (req.user_agent.blank? || !req.user_agent.downcase.include?("bot".downcase)) && !req.claude_user?
    # Files and facet searches always need a pass. Record pages and the
    # download queue need one unless the client holds a session we issued.
    if req.env["HTTP_COOKIE"].blank? || facet ||
       req.fullpath.include?("datastream_id=content") || req.path.include?("fulltext.pdf") ||
       ((req.fullpath.include?("files/") || req.fullpath.include?("download_queue")) && !req.known_session?)
      if !seen
        File.write("#{Rails.root}/log/#{DateTime.now.strftime("%F")}-challenge.log", "#{req.remote_ip} - #{req.asn} - #{req.asn_org} - #{req.path} - #{req.fingerprint} - #{Time.now}" + "\n", mode: 'a')
      end

      # Challenge until the IP passes. Waiting out the pending TTL must not
      # count as a pass, or a client that never runs the JS gets a session.
      # Cleared by ChallengeController#verify on a verified pass.
      # A pass covers PassAllowance::LIMIT requests, then the IP solves again.
      if passed.blank? || (!Cerberus::PassAllowance.free?(req) && Cerberus::PassAllowance.spend(req.remote_ip))
        req.remote_ip
      end
    end
  end
end

Rack::Attack.throttle("facet scrape", limit: 1, period: 10) do |req|
  facet = req.fullpath.include?("&f") || req.fullpath.include?("?f") || req.fullpath.include?("creator") || req.fullpath.include?("rss")
  if facet
    if req.env["HTTP_COOKIE"].blank? || !req.env["HTTP_COOKIE"].include?("cerberus_app_session")
      true
    end
  end
end

# Turnstile challenge enforcement tunables.
# CHALLENGE_MAXRETRY  - challenges served to one IP before it is banned
# CHALLENGE_PENDING_TTL - forgiveness window; an IP slower than this resets
# CHALLENGE_BANTIME   - how long the "block IP" key survives
CHALLENGE_MAXRETRY = 3
CHALLENGE_PENDING_TTL = 3600
CHALLENGE_BANTIME = 24.hours

THROTTLE_HTML = ActionView::Base.new.render(file: 'public/429.html').freeze
THROTTLED_RESPONSE = [503, {'Set-Cookie' => 'cerberus_throttled=true', 'Content-Type' => 'text/html', 'Cache-Control' => 'no-cache, no-store, max-age=0, must-revalidate', 'Pragma' => 'no-cache'}, [THROTTLE_HTML]].freeze
BLOCKED_RESPONSE = [403, {'Content-Type' => 'text/plain', 'Cache-Control' => 'no-cache, no-store, max-age=0, must-revalidate', 'Pragma' => 'no-cache'}, ["Forbidden\n"]].freeze
# The throttle page without the cerberus_throttled cookie, so a reader caught
# by "busy prefix" isn't escalated by "progressive throttle to block".
PREFIX_LIMITED_RESPONSE = [503, THROTTLED_RESPONSE[1].reject { |k, _| k == 'Set-Cookie' }.freeze, [THROTTLE_HTML]].freeze

# The responses above are frozen templates. Middleware outside Rack::Attack
# writes into the headers on the way out (BestStandardsSupport sets
# X-UA-Compatible), so a frozen hash raises and a shared one collects
# whatever the last request added. Hand each request its own copy.
def rack_attack_response(template)
  [template[0], template[1].dup, template[2]]
end

Rack::Attack.throttled_response = lambda do |env|
  # Rack::Attack runs inside the session store. Skip the session commit so
  # these responses never set a session cookie, and so a POST carrying a live
  # session can't write its sid into the shared THROTTLED_RESPONSE headers.
  env['rack.session.options'][:skip] = true if env['rack.session.options']

  if (File.read("/proc/loadavg").split[1].to_f < 5) && (env['rack.attack.matched'] == "challenged")
    # Tally challenges served to this IP. A browser clears the tally by solving
    # the widget; a client that never runs the JS climbs to the threshold and
    # gets picked up by the "block IP" blocklist above.
    req = Rack::Attack::Request.new(env)
    # An IP whose pass is used up has already solved one, and may have several
    # tabs open when the limit is reached, so its challenges don't count
    # toward the ban.
    renewing = Cerberus::PrefixPassLimit.passed?(req.remote_ip) && Cerberus::PassAllowance.used_up?(req.remote_ip)
    pending  = 0

    unless renewing
      pending_key = "rack_attack:challenge_pending:#{req.remote_ip}"
      pending = $redis.incr(pending_key)
      $redis.expire(pending_key, CHALLENGE_PENDING_TTL)
    end

    if pending >= CHALLENGE_MAXRETRY
      File.write("#{Rails.root}/log/#{DateTime.now.strftime("%F")}-challenge-ignored.log", "#{req.remote_ip} - #{req.asn} - #{req.asn_org} - #{req.fingerprint} - #{Time.now}" + "\n", mode: 'a')
      Rails.cache.write("block #{req.remote_ip}", true, expires_in: CHALLENGE_BANTIME)
    end

    u = "#{Rails.application.routes.url_helpers.root_url.chomp('/')}#{env["ORIGINAL_FULLPATH"]}"
    uri = URI(u)
    # uri.query = "challenged=true" # dropping this addition due to the inclusion of datastream_id

    # Heavier proof-of-work when the target is a download or a search with
    # facets; the bits are signed into the cdata. See Cerberus::ProofOfWork.
    pow_bits = Cerberus::ProofOfWork.bits_for(env["ORIGINAL_FULLPATH"])

    view = ActionView::Base.new(ActionController::Base.view_paths, {})
    view.assign(redirect_url: uri.to_s, site_key: ENV["TURNSTILE_SITE_KEY"],
                cdata: Cerberus::TurnstileVerifier.cdata_for(req.remote_ip, pow_bits),
                action: Cerberus::TurnstileVerifier::ACTION,
                pow_bits: pow_bits,
                pow_grace_ms: Cerberus::ProofOfWork.grace_ms_for(pow_bits),
                pow_slow: pow_bits > Cerberus::ProofOfWork::BITS)

    [418, {'Content-Type' => 'text/html', 'Cache-Control' => 'no-cache, no-store, max-age=0, must-revalidate', 'Pragma' => 'no-cache'}, [view.render(file: 'public/challenge.html.erb')]]
  else
    if env['rack.attack.matched'] == "challenged"
      # Too busy to render the challenge. Forget we saw this IP, so its next
      # request is treated as a first visit and challenged then.
      req = Rack::Attack::Request.new(env)
      $redis.zrem("rack_attack:unique_ips", req.remote_ip) rescue nil
    end
    rack_attack_response(THROTTLED_RESPONSE)
  end
end

Rack::Attack.blocklisted_response = lambda do |env|
  # See throttled_response: no session cookie on a block either.
  env['rack.session.options'][:skip] = true if env['rack.session.options']
  rack_attack_response(env['rack.attack.matched'] == "busy prefix" ? PREFIX_LIMITED_RESPONSE : BLOCKED_RESPONSE)
end

# Track requests from a special user agent.
# Rack::Attack.track("not_declared_bot") do |req|
#   req.env["HTTP_COOKIE"].blank? && !req.user_agent.blank? && !req.user_agent.downcase.include?("bot".downcase) &&
#             (req.fullpath != "/" &&
#             !(req.fullpath.include? "/users/") &&
#             !(req.fullpath.include? "/assets/") &&
#             !(req.fullpath.include? "thumbnail_") &&
#             !(req.fullpath.include? "/wowza/") &&
#             !(req.fullpath.include? "/429") &&
#             !(req.fullpath.include? "/api/"))
# end

# Rack::Attack.track("head sec fetch site none print") do |req|
#   if (!req.user_agent.blank? && !req.user_agent.downcase.include?("bot".downcase))
#     if (req.original_method.downcase == "head") && (!req.env["HTTP_SEC_FETCH_SITE"].blank? && req.env["HTTP_SEC_FETCH_SITE"] == "none") && (req.fingerprint == "dGV4dC9odG1sLGFwcGxpY2F0aW9uL3hodG1sK3htbCxhcHBsaWNhdGlvbi94bWw7cT0wLjksKi8qO3E9MC44IHwgZ3ppcCwgZGVmbGF0ZSwgYnIgfCBlbi1VUyxlbjtxPTAuOSB8IA==")
#       Rails.cache.write("block #{req.remote_ip}", true)
#     end
#   end
# end

# Track it using ActiveSupport::Notification
# ActiveSupport::Notifications.subscribe("rack.attack") do |name, start, finish, request_id, req|
#   if (req.env['rack.attack.match_type'] != :blocklist) && req.env['rack.attack.matched'] == "not_declared_bot" && req.env['rack.attack.match_type'] == :track
#     File.write("#{Rails.root}/log/#{DateTime.now.strftime("%F")}-fingerprints.log", "#{req.env['HTTP_X_FORWARDED_FOR']} - #{req.ip} | #{req.host_lookup} | #{req.fingerprint}" + "\n", mode: 'a')
#   end

#   if (req.env['rack.attack.match_type'] == :blocklist) && !req.env["HTTP_COOKIE"].blank?
#     File.write("#{Rails.root}/log/#{DateTime.now.strftime("%F")}-cookies-and-blocked.log", "#{req.env['rack.attack.matched']} - #{req.ip} | #{req.fingerprint}" + "\n", mode: 'a')
#   end

#   # googlebot
#   if (req.env['rack.attack.match_type'] == :blocklist) && req.host_lookup.include?("googlebot")
#     File.write("#{Rails.root}/log/#{DateTime.now.strftime("%F")}-google-bot.log", "#{req.env['rack.attack.matched']} - #{req.ip} | #{req.user_agent} | #{req.fingerprint}" + "\n", mode: 'a')
#   end
# end
