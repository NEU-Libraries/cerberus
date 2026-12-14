require 'digest/sha2'

module Cerberus
  # Proof-of-work on the Turnstile challenge page. LOG-ONLY: the result is
  # written to the [turnstile] pass/fail log lines and never refuses anyone.
  #
  # The puzzle reuses the signed cdata (see TurnstileVerifier.cdata_for), so a
  # solve is bound to one IP for MAX_PAGE_AGE. The browser searches nonces
  # 0, 1, 2, ... until SHA-256("#{cdata}:#{nonce}") starts with BITS zero
  # bits; that takes about 2**BITS hashes. The page gives up waiting a few
  # seconds after Turnstile succeeds and posts how far it got, so slow
  # devices are measured too.
  #
  # Because the search counts up from 0, the nonce is the number of hashes
  # tried, and nonce / ms is the device's hash rate: real devices spread
  # widely, while a pool's servers may cluster.
  #
  # The worker in public/challenge.html.erb carries no comments, so as not to
  # explain itself to scrapers. Notes for editing it:
  # - h0(len) returns only the first 32-bit word of SHA-256 over buf[0..len),
  #   which counts up to 32 leading zero bits. len must stay under 120 bytes
  #   (two blocks); the cdata prefix plus a 10-digit nonce is about 62.
  # - W, M and buf are reused on every attempt, and the nonce is incremented
  #   in place as ASCII digits. Allocating per hash made the search about 40x
  #   slower (39k vs 1.5M hashes/s in Chrome).
  # - The page posts at most POW_GRACE_MS (3000) after Turnstile succeeds,
  #   finished or not. Without Web Worker support it skips the puzzle.
  module ProofOfWork
    BITS = 18

    module_function

    def leading_zero_bits(digest)
      digest.unpack("B*").first.index("1") || digest.bytesize * 8
    end

    # One log fragment, e.g. "pow=ok bits=19 nonce=201377 ms=412".
    # Never raises: a broken puzzle must not break verify.
    def summary(params, ip)
      challenge = params["pow_challenge"].to_s
      nonce     = params["pow_nonce"].to_s
      ms        = params["pow_ms"].to_s[/\A\d{1,7}\z/] || "-"
      tried     = params["pow_tried"].to_s[/\A\d{1,10}\z/] || "-"

      return "pow=missing" if challenge.empty?
      return "pow=bad_challenge" unless TurnstileVerifier.valid_cdata?(challenge, ip)
      return "pow=unfinished tried=#{tried} ms=#{ms}" unless nonce =~ /\A\d{1,10}\z/

      bits = leading_zero_bits(Digest::SHA256.digest("#{challenge}:#{nonce}"))
      "pow=#{bits >= BITS ? 'ok' : 'short'} bits=#{bits} nonce=#{nonce} ms=#{ms}"
    rescue StandardError => e
      "pow=error:#{e.class}"
    end
  end
end
