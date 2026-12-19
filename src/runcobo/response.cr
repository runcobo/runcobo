require "http/server"
require "openssl"

class HTTP::Server::Response
  # :nodoc:
  def runcobo_secure_transport? : Bool
    @io.is_a?(OpenSSL::SSL::Socket)
  end

  # Observers can distinguish failures before a response from interrupted streams.
  def headers_sent? : Bool
    wrote_headers?
  end

  # :nodoc:
  # Discards headers and buffered output written before a failure, but keeps the
  # request ID so the client can correlate the failure with logs, and CORS
  # headers so a browser can read the error instead of reporting a CORS failure.
  def runcobo_reset_after_error(status : HTTP::Status = :internal_server_error) : Nil
    kept = headers.select { |name, _| runcobo_kept_after_error?(name) }
    reset
    kept.each { |(name, values)| headers[name] = values }
    self.status = status
  end

  private def runcobo_kept_after_error?(name : String) : Bool
    name.compare("X-Request-Id", case_insensitive: true).zero? ||
      name.compare("Vary", case_insensitive: true).zero? ||
      name.downcase.starts_with?("access-control-")
  end
end
