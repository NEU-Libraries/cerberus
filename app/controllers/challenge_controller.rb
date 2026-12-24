class ChallengeController < ApplicationController
  skip_before_filter :verify_authenticity_token, only: :verify
  layout false

  # How long a pass exempts an IP from the "challenged" throttle, unless it
  # uses up Cerberus::PassAllowance first.
  PASS_TTL = 6 * 3600

  VERIFY_FAILED_TEXT = "Verification failed. Please sign in via Shibboleth (http://repository.library.northeastern.edu/users/auth/shibboleth) or contact Library-Repository-Team@neu.edu.".freeze

  def verify
    token  = params["cf-turnstile-response"].to_s
    target = sanitize_target(params[:redirect_url].to_s)

    if token.empty?
      return render(text: "missing token", status: 400)
    end

    unless same_origin?(request.env["HTTP_ORIGIN"] || request.env["HTTP_REFERER"])
      Cerberus::TurnstileVerifier.log("[turnstile] bad origin ip=#{request.remote_ip} origin=#{request.env['HTTP_ORIGIN'].inspect} referer=#{request.env['HTTP_REFERER'].inspect}")
      return render(text: "bad origin", status: 403)
    end

    # This endpoint is safelisted, so the "busy prefix" blocklist never sees
    # it. Without this check, a refused IP could post a token it solved
    # elsewhere and pass anyway.
    if Cerberus::PrefixPassLimit.refuse?(request.remote_ip)
      Cerberus::TurnstileVerifier.log("[turnstile] busy prefix ip=#{request.remote_ip}")
      return render(file: Rails.root.join("public", "429.html").to_s, status: 503, layout: false)
    end

    result = Cerberus::TurnstileVerifier.verify(token, request.remote_ip, request.host)
    pow    = Cerberus::ProofOfWork.check(params, request.remote_ip, result.success? ? result.cdata : nil)
    traits = client_traits(result.success? ? result.cdata : params["pow_challenge"])

    if result.success? && !pow.refuse
      clear_challenge_markers

      Cerberus::TurnstileVerifier.log("[turnstile] pass ip=#{request.remote_ip} target=#{target} #{pow.log} #{traits}")
      redirect_to(target, status: 302)
    else
      # A refused proof-of-work leaves the challenge markers alone, so the
      # pending tally keeps counting toward CHALLENGE_MAXRETRY.
      codes = result.success? ? ["pow_required"] : result.error_codes
      Cerberus::TurnstileVerifier.log("[turnstile] fail ip=#{request.remote_ip} codes=#{codes.inspect} soft_fail=#{result.soft_fail} #{pow.log} #{traits}")
      render text: VERIFY_FAILED_TEXT, status: 403
    end
  end

  private

  # Retire the pending-challenge tally set by Rack::Attack.throttled_response and
  # record the pass, so this IP is not challenged again for PASS_TTL or until
  # it uses up Cerberus::PassAllowance. Then count the pass against its /24
  # for Cerberus::PrefixPassLimit.
  # Deletes before writing: if Redis dies mid-way, the IP goes unchallenged
  # rather than getting banned for a failure that was ours.
  def clear_challenge_markers
    $redis.auth(ENV["REDIS_PASSWD"])
    $redis.del("rack_attack:challenge_pending:#{request.remote_ip}")
    Cerberus::PassAllowance.reset(request.remote_ip)
    $redis.setex("rack_attack:challenge_passed:#{request.remote_ip}", PASS_TTL, "1")
    Cerberus::PrefixPassLimit.record_pass(request.remote_ip)
  rescue => e
    Cerberus::TurnstileVerifier.log("[turnstile] could not clear markers ip=#{request.remote_ip}: #{e.class}: #{e.message}")
  end

  # Log-only signals for telling browser farms from people. On 2026-12-17
  # the main farm verified 6-10 s after the page was served (people mostly
  # under 6 s) and ran on identical hardware.
  # - gap: seconds from page to verify, from the signed cdata timestamp.
  #   The server measures it, so a client cannot shorten it.
  # - tz, cores, mem, gl: the browser's time zone, CPU cores, device memory
  #   (GB) and WebGL renderer, as reported by the page. A client can fake
  #   these. A residential proxy hides the farm's location but not its time
  #   zone, and a VM without a GPU reports a software renderer.
  # - ua_os, ch_plat, nav_plat: the operating system as told by the
  #   User-Agent header, the Sec-CH-UA-Platform header (Chromium only) and
  #   navigator.platform. A farm that fakes one tends to miss the others,
  #   and the WebGL renderer names the real graphics API (Direct3D, Metal).
  # Nothing here refuses a request, and nothing is stored beyond this line.
  def client_traits(cdata)
    age   = Cerberus::TurnstileVerifier.cdata_age(cdata, request.remote_ip)
    tz    = params["env_tz"].to_s[/\A[A-Za-z0-9_+\-\/]{1,40}\z/] || "-"
    cores = params["env_cores"].to_s[/\A\d{1,3}\z/] || "-"
    mem   = params["env_mem"].to_s[/\A\d{1,3}(?:\.\d{1,2})?\z/] || "-"
    gl    = params["env_gl"].to_s.gsub(/[^A-Za-z0-9 ._,()\/+:-]/, "")[0, 80].to_s.strip
    gl    = gl.empty? ? "-" : gl.inspect
    ch    = request.env["HTTP_SEC_CH_UA_PLATFORM"].to_s.delete('"')
    ch    = ch[/\A[A-Za-z0-9 ._-]{1,20}\z/].to_s.tr(" ", "_")
    nav   = params["env_plat"].to_s[/\A[A-Za-z0-9 ._()-]{1,30}\z/].to_s.tr(" ", "_")
    "gap=#{age || '-'} tz=#{tz} cores=#{cores} mem=#{mem} gl=#{gl} " \
      "ua_os=#{ua_os(request.user_agent)} ch_plat=#{ch.empty? ? '-' : ch} nav_plat=#{nav.empty? ? '-' : nav}"
  rescue StandardError => e
    "traits=error:#{e.class}"
  end

  # The operating system a User-Agent string claims, coarsely. Android and
  # iOS come first because their strings also say Linux or Mac OS X.
  def ua_os(ua)
    ua = ua.to_s
    return "-" if ua.empty?
    case ua
    when /iPhone|iPad|iPod/   then "iOS"
    when /Android/            then "Android"
    when /CrOS/               then "ChromeOS"
    when /Windows/            then "Windows"
    when /Macintosh|Mac OS X/ then "Mac"
    when /Linux|X11/          then "Linux"
    else "other"
    end
  end

  def sanitize_target(url)
    return root_path if url.blank?
    uri = URI(url) rescue nil
    return root_path unless uri
    return root_path unless uri.host.nil? || uri.host == request.host
    uri.request_uri
  end

  # A browser sends Origin (or at least Referer) on a form POST. A request
  # with neither is a script, so it fails.
  def same_origin?(header)
    return false if header.blank?
    origin_host = URI(header).host rescue nil
    origin_host == request.host
  end
end
