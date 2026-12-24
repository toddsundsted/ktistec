require "../../../framework/model"
require "../../../framework/model/common"
require "../../../framework/util"
require "./access_token"

module OAuth2
  module Provider
    class Client
      include Ktistec::Model
      include Ktistec::Model::Common

      @@table_name = "oauth_clients"

      # Out-of-band redirect URI.
      #
      OOB_REDIRECT_URI = "urn:ietf:wg:oauth:2.0:oob"

      # Hosts that identify the user's own machine.
      #
      LOOPBACK_HOSTS = {"127.0.0.1", "[::1]", "localhost"}

      # Public identifier for a third-party application.
      #
      # When an application wants to request access to a user's
      # account, it sends this ID to identify itself. It is not a
      # secret.
      #
      @[Persistent]
      property client_id : String

      # Client secret.
      #
      # This is a confidential secret known only to the application
      # and the Ktistec server. It's used clients to authenticate
      # themselves when they exchange an authorization code for an
      # access token. This proves that the request is coming from the
      # legitimate application.
      #
      @[Persistent]
      property client_secret : String

      # A human-readable name for the application.
      #
      # The name is shown to the user on the consent screen so they
      # know which application is asking for permission.
      #
      @[Persistent]
      property client_name : String

      # A list of redirect URIs.
      #
      # This is a critical security feature. It is a list of one or
      # more URIs that the Ktistec server is allowed to redirect the
      # user back to after they have authorized the application. The
      # `redirect_uri` sent in the authorization request *must* be one
      # of the URLs in this list.
      #
      @[Persistent]
      property redirect_uris : String

      # Scopes.
      #
      # Defines the specific permissions the application is requesting
      # (e.g., `read`, `write`). The user will see these requested
      # scopes on the consent screen and must approve them. The
      # resulting access token will be limited to these permissions.
      #
      @[Persistent]
      property scope : String

      # Last accessed timestamp.
      #
      # Records when this client last accessed the server (when it
      # exchanged an authorization code for an access token). Used for
      # tracking client activity and identifying unused clients.
      #
      @[Persistent]
      @[Insignificant]
      property last_accessed_at : Time?

      # Manual registration flag.
      #
      # Indicates whether this client was registered manually by an
      # administrator (true) or through dynamic client registration
      # (false).
      #
      @[Persistent]
      property manual : Bool { false }

      has_many access_tokens

      # Returns the parsed redirect URI.
      #
      def self.parse_redirect_uri?(value : String) : URI?
        if value.ascii_only? && Ktistec::Util.absolute_uri?(value)
          uri = URI.parse(value)
          if uri.host.presence && uri.fragment.nil?
            uri
          end
        end
      rescue URI::Error
      end

      # Returns true if the redirect URI matches a registered redirect
      # URI.
      #
      # URIs must be identical, except that the port of a loopback
      # redirect URI is ignored. See RFC 8252, sections 7.3 and 8.4, and
      # RFC 9700, section 4.1.3.
      #
      def registered_redirect_uri?(value : String) : Bool
        registered = redirect_uris.split
        return true if registered.includes?(value)
        return false unless (uri = loopback_uri_without_port?(value))
        registered.any? { |other| loopback_uri_without_port?(other) == uri }
      end

      private def loopback_uri_without_port?(value : String) : URI?
        uri = self.class.parse_redirect_uri?(value)
        if uri && uri.scheme == "http" && uri.host.in?(LOOPBACK_HOSTS)
          uri.port = nil
          uri
        end
      end

      validates(client_name) { "must be present" unless client_name.presence }

      validates(redirect_uris) do
        if redirect_uris.presence
          errors =
            redirect_uris.split.reject do |uri|
              uri == OOB_REDIRECT_URI || self.class.parse_redirect_uri?(uri)
            end
          "invalid URIs: #{errors.join(", ")}" if errors.presence
        else
          "must be present"
        end
      end

      def after_validate
        self.redirect_uris = self.redirect_uris.split.join(" ")
      end

      def before_destroy
        access_tokens.each(&.destroy)
      end
    end
  end
end
