require 'ipaddr'

module Cerberus
  # Counts the distinct IPs from one /24 (IPv4) or /48 (IPv6) that passed
  # Turnstile in the last WINDOW seconds. Once LIMIT of them have passed,
  # other IPs from that prefix are refused until the passes age out.
  #
  # Aimed at pools that solve Turnstile one IP at a time: each IP is quiet,
  # but its /24 sends dozens of passes a day where a normal /24 sends one.
  # A replay of the 2026-12-09 log at 10 per 6 hours stopped 47.5% of the
  # day's passes, all from 75 /24s that each sent 56+ IPs with identical
  # Accept-Language headers.
  #
  # Used by ChallengeController (record_pass, and busy? before accepting a
  # pass) and by Rack::Attack's "busy prefix" blocklist (busy?).
  module PrefixPassLimit
    LIMIT  = 10
    WINDOW = 6 * 3600

    module_function

    def prefix_for(ip)
      addr = IPAddr.new(ip.to_s)
      bits = addr.ipv4? ? 24 : 48
      "#{addr.mask(bits)}/#{bits}"
    rescue StandardError
      nil
    end

    def key_for(prefix)
      "rack_attack:prefix_passes:#{prefix}"
    end

    # A sorted set per prefix: member = IP, score = time of its latest pass,
    # so an IP that passes twice still counts once.
    def record_pass(ip, now = Time.now.to_f)
      prefix = prefix_for(ip)
      return if prefix.nil?

      key = key_for(prefix)
      $redis.zadd(key, now, ip.to_s)
      $redis.zremrangebyscore(key, "-inf", now - WINDOW)
      $redis.expire(key, WINDOW)
    end

    # Read-only. It must never record anything: if refused IPs were counted,
    # they would keep a prefix busy long after its passes aged out.
    def busy?(ip, now = Time.now.to_f)
      prefix = prefix_for(ip)
      return false if prefix.nil?

      $redis.zcount(key_for(prefix), now - WINDOW, "+inf") >= LIMIT
    end

    def passed?(ip)
      !$redis.get("rack_attack:challenge_passed:#{ip}").nil?
    end

    # True when this IP should be refused: its prefix is busy and the IP
    # itself has not passed. Fails open, so a Redis outage blocks no one.
    def refuse?(ip)
      busy?(ip) && !passed?(ip)
    rescue StandardError
      false
    end
  end
end
