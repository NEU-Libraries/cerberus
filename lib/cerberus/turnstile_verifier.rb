require 'net/http'
require 'json'
require 'uri'
require 'time'
require 'openssl'

module Cerberus
  module TurnstileVerifier
    ENDPOINT = URI("https://challenges.cloudflare.com/turnstile/v0/siteverify").freeze

    # Sent as data-action on the widget; siteverify echoes it back.
    ACTION = "drs-challenge".freeze

    # Oldest token we accept, from challenge_ts. Cloudflare allows 300s, which
    # leaves a solver service time to hand a token to another client.
    MAX_TOKEN_AGE = 60

    # Oldest challenge page we accept a token from, from the cdata timestamp.
    MAX_PAGE_AGE = 600

    # cdata is the cdata siteverify echoed back (nil when it said no), so the
    # caller can read the proof-of-work bits the page was served with.
    Result = Struct.new(:success?, :error_codes, :soft_fail, :cdata)

    # Binds a challenge page to the IP it was served to, and to the
    # proof-of-work bits it asked for: "ts-bits-signature". Sent as data-cdata
    # (Turnstile allows up to 255 of [A-Za-z0-9_-]); siteverify echoes it back,
    # and cdata_bits checks it against the IP that posts the token. A token
    # solved on one IP then fails when another IP posts it, and a client
    # cannot lower the bits without breaking the signature.
    def self.cdata_for(ip, bits = ProofOfWork::BITS, now = Time.now.to_i)
      "#{now}-#{bits.to_i}-#{signature(ip, now, bits.to_i)}"
    end

    # The bits a valid cdata carries, or nil when it is forged, too old or
    # for another IP. The two-part "ts-signature" form is what pages served
    # before the bits were added carry; it means the base bits. It can be
    # dropped once those pages are older than MAX_PAGE_AGE.
    def self.cdata_bits(cdata, ip, now = Time.now.to_i)
      parts = cdata.to_s.split("-")
      case parts.size
      when 3 then ts, bits, sig = parts
      when 2 then ts, sig = parts
      else return nil
      end
      return nil unless ts =~ /\A\d{1,12}\z/ && (bits.nil? || bits =~ /\A\d{1,2}\z/)
      age = now - ts.to_i
      return nil if age < 0 || age > MAX_PAGE_AGE
      expected = bits ? signature(ip, ts.to_i, bits.to_i) : signature(ip, ts.to_i)
      return nil unless secure_compare(sig, expected)
      bits ? bits.to_i : ProofOfWork::BITS
    end

    def self.valid_cdata?(cdata, ip, now = Time.now.to_i)
      !cdata_bits(cdata, ip, now).nil?
    end

    # Seconds since the challenge page was served, from a valid cdata's
    # signed timestamp, or nil when the cdata is forged, too old or for
    # another IP. The server sets the timestamp, so a client cannot make
    # the gap look shorter than it was.
    def self.cdata_age(cdata, ip, now = Time.now.to_i)
      return nil unless valid_cdata?(cdata, ip, now)
      now - cdata.to_s.split("-").first.to_i
    end

    # Writes a [turnstile] line to log/<date>-turnstile.log, ending in at=
    # (server local time, to the second, as in the Apache access log). The
    # file is per release, so deploys clear old ones. With rails true, it also sends
    # the line to production.log, for errors someone would look for there.
    # If the file cannot be written, the line goes to production.log instead.
    def self.log(line, rails = false)
      line = "#{line} at=#{Time.now.iso8601}"
      Rails.logger.warn(line) if rails
      File.write(Rails.root.join("log", "#{Time.now.strftime('%F')}-turnstile.log").to_s, line + "\n", mode: "a")
    rescue StandardError
      Rails.logger.warn(line) unless rails
    end

    def self.verify(token, remoteip, host)
      http = Net::HTTP.new(ENDPOINT.host, ENDPOINT.port)
      http.use_ssl = true
      http.open_timeout = 3
      http.read_timeout = 5

      req = Net::HTTP::Post.new(ENDPOINT.request_uri)
      req.set_form_data(
        "secret"   => ENV["TURNSTILE_SECRET_KEY"],
        "response" => token,
        "remoteip" => remoteip
      )

      resp = http.request(req)

      if resp.is_a?(Net::HTTPSuccess)
        body = JSON.parse(resp.body) rescue {}
        unless body["success"] == true
          return Result.new(false, body["error-codes"] || [], false)
        end
        problems = check_claims(body, remoteip, host)
        Result.new(problems.empty?, problems, false, body["cdata"])
      else
        log("[turnstile] non-2xx from siteverify: #{resp.code}", true)
        Result.new(false, ["http_#{resp.code}"], true)
      end
    rescue Timeout::Error, Net::OpenTimeout, Net::ReadTimeout, Errno::ECONNREFUSED, OpenSSL::SSL::SSLError => e
      log("[turnstile] net error: #{e.class}: #{e.message}", true)
      Result.new(false, ["net_error"], true)
    end

    # The fields siteverify returns beside "success". Each failed check adds
    # one code to the result, so the fail log says which claim was wrong.
    def self.check_claims(body, remoteip, host, now = Time.now)
      problems = []
      problems << "hostname_mismatch:#{body['hostname']}" unless body["hostname"] == host
      problems << "action_mismatch:#{body['action']}"     unless body["action"] == ACTION
      problems << "cdata_mismatch"                        unless valid_cdata?(body["cdata"], remoteip, now.to_i)

      issued = Time.iso8601(body["challenge_ts"].to_s) rescue nil
      if issued.nil?
        problems << "challenge_ts_missing"
      elsif now - issued > MAX_TOKEN_AGE
        problems << "token_too_old:#{(now - issued).round}s"
      end

      problems
    end

    def self.signature(ip, ts, bits = nil)
      key = Cerberus::Application.config.secret_token
      msg = "turnstile-cdata:#{ip}:#{ts}"
      msg += ":#{bits}" if bits
      OpenSSL::HMAC.hexdigest("SHA256", key, msg)[0, 40]
    end

    def self.secure_compare(a, b)
      return false unless a.bytesize == b.bytesize
      l = a.unpack("C*")
      res = 0
      b.each_byte { |byte| res |= byte ^ l.shift }
      res == 0
    end
  end
end
