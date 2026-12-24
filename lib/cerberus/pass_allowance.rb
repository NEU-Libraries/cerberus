module Cerberus
  # Counts what one IP fetches on a Turnstile pass. After LIMIT requests the
  # pass is used up and the IP is challenged again; solving resets the count.
  #
  # A pass is keyed on the IP alone, so a scraper that solves once in a
  # browser (Trawl, for one) could otherwise send plain HTTP requests from
  # that IP until the pass expires. With a limit, each batch costs a solve.
  # In the access logs of 2026-12-14 to 2026-12-17, 14 of 19,400 passes
  # were followed by more than 30 content requests within 6 hours.
  #
  # Only requests the "challenged" throttle would challenge are counted. The
  # pass key itself is left in place: PrefixPassLimit refuses an IP without
  # one when its prefix is busy, and this IP should be challenged instead.
  module PassAllowance
    LIMIT = 30
    # At least ChallengeController::PASS_TTL, so a count outlives its pass.
    TTL   = 6 * 3600

    # A range starting past byte 0: a PDF viewer or media player carrying on
    # with a file it has already opened.
    CONTINUED_RANGE = /\Abytes=0*[1-9]/

    module_function

    def key_for(ip)
      "rack_attack:pass_used:#{ip}"
    end

    # Counts one request. True when the pass was already used up.
    def spend(ip)
      key  = key_for(ip)
      used = $redis.incr(key)
      $redis.expire(key, TTL)
      used > LIMIT
    end

    # Read-only.
    def used_up?(ip)
      $redis.get(key_for(ip)).to_i > LIMIT
    end

    def reset(ip)
      $redis.del(key_for(ip))
    end

    # Requests that neither count nor get challenged again: thumbnails, and
    # the later ranges of an open file. Only under the file routes, because
    # every other page ignores a Range header and answers in full.
    def free?(req)
      if req.path.start_with?("/downloads/")
        return true if req.GET["datastream_id"].to_s.start_with?("thumbnail")
      elsif req.path !~ ProofOfWork::FULLTEXT_PATH
        return false
      end
      !!(req.env["HTTP_RANGE"].to_s =~ CONTINUED_RANGE)
    rescue StandardError
      false
    end
  end
end
