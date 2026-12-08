# Module for doing very simple impression logging.
# Uses session hash to determine uniqueness, only writes unique views.
module Cerberus::ControllerHelpers::ViewLogger

  # Captures the first-byte-pos of a byte Range header, e.g. "bytes=1048576-".
  # An empty capture is a suffix range ("bytes=-500"), which also skips byte 0.
  RANGE_START = /\Abytes=\s*(\d*)\s*-/

  def log_action(action, status, id = nil)
    # A ranged request that starts past byte 0 continues a transfer that the
    # opening request (no Range, or bytes=0-) already logged. Large files and
    # PDF viewers send hundreds of these, and each one would queue an
    # ImpressionCreateJob whose throttle validation only rejects it anyway.
    return if range_continuation?

    id ||= params[:id]

    if request.session_options[:id].blank?
      session = "direct"
    else
      session = request.session_options[:id]
    end

    ip = request.remote_ip

    if request.referrer.blank?
      ref = "direct"
    else
      ref = request.referrer
    end

    u_a = request.user_agent

    # Impression.create(pid: id, session_id: session, action: action, ip_address: ip,
    #                       referrer: ref, user_agent: u_a, status: status)

    Cerberus::Application::Queue.push(ImpressionCreateJob.new(id, session, action, ip, ref, u_a, status))
  end

  private

  def range_continuation?
    range = request.headers["Range"]
    return false if range.blank?

    match = RANGE_START.match(range)
    # Malformed or non-byte ranges: log as before rather than guess.
    return false if match.nil?

    match[1].empty? || match[1].to_i > 0
  end
end
