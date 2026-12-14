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

    Result = Struct.new(:success?, :error_codes, :soft_fail)

    # Binds a challenge page to the IP it was served to. Sent as data-cdata
    # (Turnstile allows up to 255 of [A-Za-z0-9_-]); siteverify echoes it back,
    # and valid_cdata? checks it against the IP that posts the token. A token
    # solved on one IP then fails when another IP posts it.
    def self.cdata_for(ip, now = Time.now.to_i)
      "#{now}-#{signature(ip, now)}"
    end

    def self.valid_cdata?(cdata, ip, now = Time.now.to_i)
      ts, sig = cdata.to_s.split("-", 2)
      return false unless ts =~ /\A\d+\z/ && sig
      age = now - ts.to_i
      return false if age < 0 || age > MAX_PAGE_AGE
      secure_compare(sig, signature(ip, ts.to_i))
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
        Result.new(problems.empty?, problems, false)
      else
        Rails.logger.warn("[turnstile] non-2xx from siteverify: #{resp.code}")
        Result.new(false, ["http_#{resp.code}"], true)
      end
    rescue Timeout::Error, Net::OpenTimeout, Net::ReadTimeout, Errno::ECONNREFUSED, OpenSSL::SSL::SSLError => e
      Rails.logger.warn("[turnstile] net error: #{e.class}: #{e.message}")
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

    def self.signature(ip, ts)
      key = Cerberus::Application.config.secret_token
      OpenSSL::HMAC.hexdigest("SHA256", key, "turnstile-cdata:#{ip}:#{ts}")[0, 40]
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
