require 'ipaddr'
require 'zlib'
require 'fileutils'

module Cerberus
  # IPv4 address -> origin ASN and registry, from a table in Redis, in place
  # of a live Team Cymru DNS lookup per request. Cymru's DNS answers through
  # public resolvers failed for ~70% of lookups (2026-12-15), and each failure
  # held a worker for the full resolver timeout.
  #
  # Built daily by `rake cerberus:asn_table:refresh` from two public sources:
  #   * CAIDA RouteViews prefix-to-AS (pfx2as): BGP prefix -> origin ASN.
  #     Prefixes nest; the most specific one wins, as in routing.
  #   * The five RIR delegated-extended files (APNIC mirrors all five):
  #     address block -> registry, country, allocation date.
  #
  # Stored as one sorted set. Each member is a run of addresses that share an
  # ASN and a registry block, "start|end|asn|cc|rir|date" with start and end
  # as integers, scored by its end. A lookup asks for the first member whose
  # end is >= the address, then checks that its start is <= the address.
  #
  # Never give these keys a TTL. Production Redis evicts with volatile-lru
  # (only keys that have a TTL can be evicted), so a key without one is never
  # evicted. With a TTL the table could vanish under memory pressure, and
  # every lookup would fall back to DNS until the next refresh.
  module AsnTable
    KEY      = "asn_table".freeze
    LOADING  = "asn_table:loading".freeze
    META     = "asn_table:meta".freeze
    LOCK     = "asn_table:lock".freeze
    LOCK_TTL = 1800
    # Scored past every IPv4 address, so a lookup on a loaded table always
    # gets a member back. An empty answer then means the table is missing.
    SENTINEL = "sentinel".freeze
    SENTINEL_SCORE = 1 << 32

    CAIDA_BASE = "https://publicdata.caida.org/datasets/routing/routeviews-prefix2as".freeze
    RIR_URLS = {
      "ripencc" => "https://ftp.apnic.net/stats/ripe-ncc/delegated-ripencc-extended-latest",
      "arin"    => "https://ftp.apnic.net/stats/arin/delegated-arin-extended-latest",
      "apnic"   => "https://ftp.apnic.net/stats/apnic/delegated-apnic-extended-latest",
      "lacnic"  => "https://ftp.apnic.net/stats/lacnic/delegated-lacnic-extended-latest",
      "afrinic" => "https://ftp.apnic.net/stats/afrinic/delegated-afrinic-extended-latest"
    }.freeze

    # A build smaller than this, or one that can't place 8.8.8.8 in AS15169,
    # is refused and yesterday's table stays live.
    MIN_ROWS = 300_000
    BATCH = 5_000

    IPV4 = /\A\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}\z/

    module_function

    # Cymru's TXT layout, "ASN | range | CC | rir | date", so req.asn and
    # req.rir read it unchanged. "" when the table has no route for the
    # address (Cymru would answer NA). nil when the table can't be read
    # (missing, Redis down, not IPv4): the caller falls back to DNS.
    def lookup(ip)
      ip = ip.to_s
      return nil unless ip =~ IPV4
      x = IPAddr.new(ip).to_i
      member = $redis.zrangebyscore(KEY, x, "+inf", limit: [0, 1]).first
      return nil if member.nil?
      s, e, asn, cc, rir, date = member.split("|", -1)
      return "" if s == SENTINEL || s.to_i > x
      "#{asn} | #{int_to_ip(s.to_i)}-#{int_to_ip(e.to_i)} | #{cc} | #{rir} | #{date}"
    rescue StandardError
      nil
    end

    # Returns the row count, or nil when another refresh holds the lock (the
    # daily run and the "reload if missing" check can meet). The lock has a
    # TTL so a killed run frees it; volatile-lru may evict it early, which
    # only risks two runs at once, as before the lock existed.
    def refresh!(dir = Rails.root.join("tmp", "asn_table").to_s)
      return nil unless $redis.set(LOCK, Process.pid.to_s, nx: true, ex: LOCK_TTL)
      begin
        fetch!(dir)
        rows = build(dir)
        load!(rows, File.read(File.join(dir, "pfx2as.name")).strip)
      ensure
        $redis.del(LOCK)
      end
    end

    # True when the table is in Redis. Production Redis keeps nothing on disk
    # (an infrastructure constraint), so a reboot or Redis restart drops the
    # table; `rake cerberus:asn_table:ensure` checks this every 15 minutes.
    def present?(redis = $redis)
      redis.exists(KEY)
    end

    # Downloads into dir with curl, which every host here has and whose TLS
    # is current. Any failure raises before the table is touched.
    def fetch!(dir)
      FileUtils.mkdir_p(dir)
      log_path = File.join(dir, "pfx2as-creation.log")
      curl!("#{CAIDA_BASE}/pfx2as-creation.log", log_path)
      latest = File.readlines(log_path).reject { |l| l.start_with?("#") || l.strip.empty? }.last.to_s.split[2]
      raise "no pfx2as file named in #{log_path}" if latest.nil?
      curl!("#{CAIDA_BASE}/#{latest}", File.join(dir, "pfx2as.gz"))
      File.write(File.join(dir, "pfx2as.name"), latest)
      RIR_URLS.each { |rir, url| curl!(url, File.join(dir, "delegated-#{rir}")) }
    end

    def curl!(url, path)
      ok = system("curl", "-sSfL", "--max-time", "600", "-o", "#{path}.part", url)
      raise "download failed: #{url}" unless ok && File.size?("#{path}.part")
      File.rename("#{path}.part", path)
    end

    # Returns [[start, end, asn, cc, rir, date], ...], sorted, no overlaps.
    def build(dir)
      blocks = registry_blocks(dir)
      runs = flatten(prefixes(File.join(dir, "pfx2as.gz")))
      rows = split_by_registry(runs, blocks)
      check!(rows)
      rows
    end

    # [start, end, rir, cc, date] for every allocated or assigned IPv4 block.
    def registry_blocks(dir)
      blocks = []
      RIR_URLS.each_key do |rir|
        File.foreach(File.join(dir, "delegated-#{rir}")) do |line|
          f = line.chomp.split("|")
          next unless f.length >= 7 && f[2] == "ipv4" && (f[6] == "allocated" || f[6] == "assigned")
          s = IPAddr.new(f[3]).to_i
          date = f[5] =~ /\A\d{8}\z/ ? "#{f[5][0, 4]}-#{f[5][4, 2]}-#{f[5][6, 2]}" : ""
          blocks << [s, s + f[4].to_i - 1, f[0], f[1], date]
        end
      end
      blocks.sort_by! { |b| b[0] }
    end

    # [start * 64 + length, asn] per prefix: one integer sorts by start, then
    # shortest (widest) first, which is the order flatten needs. A prefix
    # announced by several ASNs ("6079_1234") keeps the first.
    def prefixes(path)
      list = []
      Zlib::GzipReader.open(path) do |gz|
        gz.each_line do |line|
          addr, len, asn = line.split
          len = len.to_i
          next if len < 8 || len > 32
          list << [IPAddr.new(addr).to_i * 64 + len, asn.split(/[_,]/).first.to_i]
        end
      end
      list.sort_by! { |p| p[0] }
    end

    # Nested prefixes -> runs that don't overlap, each with the ASN of the
    # most specific prefix covering it. Adjacent runs with the same ASN merge.
    def flatten(list)
      runs = []
      stack = [] # [end, asn] of the prefixes open at the cursor
      cur = 0
      emit = lambda do |a, b, asn|
        next if a > b
        last = runs.last
        if last && last[2] == asn && last[1] == a - 1
          last[1] = b
        else
          runs << [a, b, asn]
        end
      end
      list.each do |key, asn|
        s = key >> 6
        e = s + (1 << (32 - (key & 63))) - 1
        while !stack.empty? && stack.last[0] < s
          te, ta = stack.pop
          emit.call(cur, te, ta)
          cur = te + 1 if te + 1 > cur
        end
        emit.call(cur, s - 1, stack.last[1]) unless stack.empty?
        cur = s
        stack << [e, asn]
      end
      until stack.empty?
        te, ta = stack.pop
        emit.call(cur, te, ta)
        cur = te + 1 if te + 1 > cur
      end
      runs
    end

    # Cut each run wherever a registry block starts or ends, so every row
    # carries exactly one registry. Both lists are sorted, so one pass does it.
    def split_by_registry(runs, blocks)
      rows = []
      i = 0
      runs.each do |s, e, asn|
        x = s
        while x <= e
          i += 1 while i < blocks.length && blocks[i][1] < x
          b = blocks[i]
          if b && b[0] <= x
            stop = [e, b[1]].min
            rows << [x, stop, asn, b[3], b[2], b[4]]
          else
            stop = b ? [e, b[0] - 1].min : e
            rows << [x, stop, asn, "", "", ""]
          end
          x = stop + 1
        end
      end
      rows
    end

    def check!(rows)
      raise "only #{rows.length} rows; refusing to load" if rows.length < MIN_ROWS
      google = IPAddr.new("8.8.8.8").to_i
      row = rows.bsearch { |r| r[1] >= google }
      unless row && row[0] <= google && row[2] == 15169
        raise "8.8.8.8 is not in AS15169 (#{row.inspect}); refusing to load"
      end
    end

    # Loads into a scratch key, then RENAME swaps it in at once: readers see
    # the old table or the new one, never a half-built one.
    def load!(rows, source)
      $redis.del(LOADING)
      rows.each_slice(BATCH) do |batch|
        $redis.zadd(LOADING, batch.map { |r| [r[1], r.join("|")] })
      end
      $redis.zadd(LOADING, [[SENTINEL_SCORE, SENTINEL]])
      $redis.rename(LOADING, KEY)
      $redis.mapped_hmset(META, "built_at" => Time.now.to_s, "source" => source, "rows" => rows.length)
      rows.length
    end

    def int_to_ip(n)
      IPAddr.new(n, Socket::AF_INET).to_s
    end
  end
end
