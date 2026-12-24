require 'digest/sha2'

module Cerberus
  # Proof-of-work on the Turnstile challenge page, in three tiers. All are
  # enforced: a pass without a solution at its bits is refused.
  #
  # - BITS (base): every other challenge. Log-only until 2026-12-24. In the
  #   logs of 2026-12-16 to 2026-12-21, 7,483 of 7,490 passes at these bits
  #   had a solution (median 216 ms, 99% under 1.7 s); the other 7 were slow
  #   devices cut off by the page's 3 s grace. Enforcing it means a client
  #   that gets a Turnstile token without running this page is refused.
  # - DOWNLOAD_BITS: for a challenge whose target is a file
  #   download (see download?). The download farm solves about once per exit
  #   IP (1,581 passes from 1,574 IPs on 2026-12-15), so nearly every farm IP
  #   pays, while a person pays once per PASS_TTL. This is rate shaping, not
  #   a filter: it slows the farm and leaves headroom for real users.
  # - FACET_BITS: for a challenge whose target is a search with
  #   facets (an f[...] parameter). The pool's first request through each
  #   exit IP is a deep facet URL (53% of IPs on 2026-12-14), while a person
  #   rarely arrives on one, so the cost lands on the pool. Checked before
  #   DOWNLOAD_BITS.
  #
  # The puzzle reuses the signed cdata (see TurnstileVerifier.cdata_for),
  # which also carries the bits, so a solve is bound to one IP for
  # MAX_PAGE_AGE and a client cannot lower the bits. The browser searches
  # nonces 0, 1, 2, ... until SHA-256("#{cdata}:#{nonce}") starts with that
  # many zero bits; that takes about 2**bits hashes. Real browsers do about
  # 1.1-1.4M hashes/s, so FACET_BITS = 22 averages ~3.5 s (1 in 20 over 10 s).
  # Keep FACET_BITS at 23 or below: the Turnstile token must reach verify
  # within MAX_TOKEN_AGE (60 s) of being issued, and the slow tail at 24
  # bits passes that.
  #
  # Because the search counts up from 0, the nonce is the number of hashes
  # tried, and nonce / ms is the device's hash rate.
  #
  # The worker in public/challenge.html.erb carries no comments, so as not to
  # explain itself to scrapers. Notes for editing it:
  # - h0(len) returns only the first 32-bit word of SHA-256 over buf[0..len),
  #   which counts up to 32 leading zero bits. len must stay under 120 bytes
  #   (two blocks); the cdata prefix plus a 10-digit nonce is about 66.
  # - W, M and buf are reused on every attempt, and the nonce is incremented
  #   in place as ASCII digits. Allocating per hash made the search about 40x
  #   slower (39k vs 1.5M hashes/s in Chrome).
  # - The page posts at most grace_ms_for(bits) after Turnstile succeeds,
  #   finished or not. In an enforced tier the grace is 0, meaning the page
  #   waits for the solution. Without Web Worker support it skips the puzzle,
  #   which an enforced tier then refuses.
  module ProofOfWork
    BITS          = 18
    DOWNLOAD_BITS = 20
    FACET_BITS    = 22

    # A facet parameter in a query string: f[...] raw or percent-encoded.
    FACET_PARAM = /(?:\A|&)f(?:\[|%5B)/i

    # A file download: a content datastream, or a core file's full-text PDF.
    # Thumbnails and other datastreams stay in the base tier.
    DOWNLOAD_PATH  = %r{\A/downloads/}
    DOWNLOAD_QUERY = /(?:\A|&)datastream_id=content(?:&|\z)/
    FULLTEXT_PATH  = %r{\A/files/[^/]+/fulltext\.pdf\z}

    Result = Struct.new(:log, :refuse)

    module_function

    # The bits for a challenge served for this path ("/x?f%5Ba%5D%5B%5D=b").
    def bits_for(fullpath)
      path, query = fullpath.to_s.split("?", 2)
      query = query.to_s
      return FACET_BITS if query =~ FACET_PARAM
      return DOWNLOAD_BITS if download?(path.to_s, query)
      BITS
    end

    def download?(path, query)
      (path =~ DOWNLOAD_PATH && query =~ DOWNLOAD_QUERY) || path =~ FULLTEXT_PATH ? true : false
    end

    # To make the base tier log-only again, change >= to >.
    def enforced?(bits)
      bits.to_i >= BITS
    end

    # How long the page waits after Turnstile before posting without a
    # solution. 0 means it waits for the solution.
    def grace_ms_for(bits)
      enforced?(bits) ? 0 : 3000
    end

    def leading_zero_bits(digest)
      digest.unpack("B*").first.index("1") || digest.bytesize * 8
    end

    # Checks the posted solution. turnstile_cdata is the cdata siteverify
    # echoed back; when given, it decides the bits needed, and the solution
    # must be for that same cdata, so a client cannot swap in a cheaper
    # challenge. Without it (Turnstile said no), the posted challenge decides
    # the bits, for the log only.
    #
    # Returns log, e.g. "pow=ok bits=23 need=22 nonce=4012377 ms=3310", and
    # refuse: true only in an enforced tier without a valid solution.
    # Never raises. An error refuses in an enforced tier.
    def check(params, ip, turnstile_cdata = nil)
      enforce   = false
      challenge = params["pow_challenge"].to_s
      nonce     = params["pow_nonce"].to_s
      ms        = params["pow_ms"].to_s[/\A\d{1,7}\z/] || "-"
      tried     = params["pow_tried"].to_s[/\A\d{1,10}\z/] || "-"

      need    = TurnstileVerifier.cdata_bits(turnstile_cdata || challenge, ip)
      enforce = enforced?(need)
      need_s  = "need=#{need || '-'}"

      return Result.new("pow=missing #{need_s}", enforce) if challenge.empty?
      if turnstile_cdata && challenge != turnstile_cdata
        return Result.new("pow=other_challenge #{need_s}", enforce)
      end
      unless TurnstileVerifier.valid_cdata?(challenge, ip)
        return Result.new("pow=bad_challenge #{need_s}", enforce)
      end
      unless nonce =~ /\A\d{1,10}\z/
        return Result.new("pow=unfinished #{need_s} tried=#{tried} ms=#{ms}", enforce)
      end

      bits = leading_zero_bits(Digest::SHA256.digest("#{challenge}:#{nonce}"))
      ok = bits >= (need || BITS)
      Result.new("pow=#{ok ? 'ok' : 'short'} bits=#{bits} #{need_s} nonce=#{nonce} ms=#{ms}", enforce && !ok)
    rescue StandardError => e
      Result.new("pow=error:#{e.class}", enforce == true)
    end
  end
end
