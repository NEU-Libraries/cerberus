require 'ipaddr'

module Cerberus
  # Rails 3.2's request.remote_ip prefers Client-IP and X-Forwarded-For over
  # the connection address, and both are whatever the client chose to send.
  # A client sending "X-Forwarded-For: 129.10.1.1" was treated as on campus,
  # so it skipped every Rack::Attack rule.
  #
  # This middleware runs first. It deletes Client-IP from every request
  # (nothing of ours sets it), and deletes X-Forwarded-For unless the
  # connection comes from a network we control. Behind a load balancer or F5
  # in one of those ranges, its X-Forwarded-For is kept and Rails reads the
  # real client from it, so nothing needs changing if one is added.
  #
  # Working on the Rack env also catches "X_Forwarded_For", which Rack maps
  # to the same HTTP_X_FORWARDED_FOR key.
  class ForwardedHeaderGuard
    # Connections from these ranges may carry X-Forwarded-For. If a proxy or
    # load balancer ever sits OUTSIDE them, add its address here. Otherwise
    # every visitor will look like the proxy, and the strip log fills at once.
    TRUSTED_PROXIES = %w(
      127.0.0.1/32
      10.0.0.0/8
      129.10.0.0/16
      155.33.0.0/16
    ).map { |cidr| IPAddr.new(cidr) }.freeze

    def initialize(app)
      @app = app
    end

    def call(env)
      client_ip = env.delete('HTTP_CLIENT_IP')
      forwarded = env['HTTP_X_FORWARDED_FOR']
      peer = env['REMOTE_ADDR'].to_s

      if (client_ip || forwarded) && !trusted_proxy?(peer)
        env.delete('HTTP_X_FORWARDED_FOR')
        log_strip(env, peer, forwarded, client_ip)
      end

      @app.call(env)
    end

    private

    def trusted_proxy?(ip)
      addr = IPAddr.new(ip)
      TRUSTED_PROXIES.any? { |range| range.include?(addr) }
    rescue StandardError
      false
    end

    def log_strip(env, peer, forwarded, client_ip)
      File.write("#{Rails.root}/log/#{DateTime.now.strftime("%F")}-forwarded-stripped.log",
                 "#{peer} - xff=#{forwarded.inspect} - client_ip=#{client_ip.inspect} - #{env['PATH_INFO']} - #{Time.now}\n",
                 mode: 'a')
    rescue StandardError
      nil
    end
  end
end
