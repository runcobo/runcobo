require "uuid"
require "../request_info"
require "../locale"

module HTTP
  class Request
    property request_id : String?
    # :nodoc:
    property runcobo_request_info : Runcobo::RequestInfo?

    private def request_info : Runcobo::RequestInfo
      runcobo_request_info || Runcobo::RequestInfo.new(self)
    end

    delegate scheme, protocol, host, port, base_url, remote_ip, ssl?, to: request_info

    # The full address the client asked for, query string included, with the
    # scheme, host and port the client used (through trusted proxies):
    # `"https://api.example.com/posts?page=2"`. `uri` from the standard library
    # has only what reached this server, often an internal host behind a proxy.
    def url : String
      "#{base_url}#{resource}"
    end

    # The locale in `available` that best matches the request's
    # `Accept-Language` header, or `default` when none does (or the header is
    # missing). The result is spelled as it is in `available`.
    #
    # ```
    # # Accept-Language: zh-CN,zh;q=0.9,en;q=0.8
    # request.preferred_locale(["en", "zh-CN"], default: "en") # => "zh-CN"
    # ```
    #
    # Ranges are tried by quality, highest first, each matched as a whole tag
    # and then by shorter prefixes (`en-US` matches `en`). A bare language
    # (`zh`) also matches the first available locale of that language
    # (`zh-CN`); `zh-TW` does not match `zh-CN`.
    def preferred_locale(available : Enumerable(String), *, default : String) : String
      Runcobo::Locale.negotiate(headers.get?("Accept-Language").try(&.join(',')), available, default: default)
    end
  end
end
