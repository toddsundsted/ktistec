require "crypto/bcrypt/password"

require "../framework/ext/openssl"
require "../framework/model"
require "../framework/model/common"
require "../utils/paths"
require "./oauth2/provider/access_token"
require "./activity_pub/actor"
require "./feed"
require "./last_time"
require "./session"

private def check_language?(language)
  language.nil? || language =~ Ktistec::Constants::LANGUAGE_RE
end

private def check_timezone?(timezone)
  Time::Location.load(timezone)
rescue Time::Location::InvalidLocationNameError
end

# An ActivityPub account.
#
# Also an account.
#
class Account
  include Ktistec::Model
  include Ktistec::Model::Common

  PINNED_COLLECTION_LIMIT = 8

  @[Persistent]
  property username : String

  @[Persistent]
  getter encrypted_password : String

  @[Assignable]
  @password : String?

  # NOTE: Password encryption and key generation should be expensive
  # operations in normal use cases. Parameterize `cost` and `size` so
  # that they can be redefined in test, where the expense just makes
  # the tests run more slowly.

  # :nodoc:
  private def cost
    12
  end

  # :nodoc:
  private def size
    2048
  end

  # Checks the given password against the encrypted password.
  #
  def check_password(password)
    Crypto::Bcrypt::Password.new(encrypted_password).verify(password)
  end

  # handle two use cases common in bulk assignment: 1) account
  # creation, in which it should accept *and validate* any value
  # including a blank string (the user just hits submit on the form),
  # 2) account update, in which it should *ignore* a blank value (the
  # user left the field empty and did not intend to change the
  # password).

  def password=(password)
    if (password && new_record?) || (password = password.presence)
      @encrypted_password = Crypto::Bcrypt::Password.create(password, self.cost).to_s
      changed!(:encrypted_password)
      @password = password
    end
  end

  def password
    @password
  end

  def before_validate
    if changed?(:username)
      clear_changed!(:username)
      if (username = self.username)
        host = Ktistec.host
        self.iri = "#{host}/actors/#{username}"
      end
    end
  end

  def validate_model
    if (username = @username)
      messages = [] of String
      messages << "is too short" unless username.size >= 1
      messages << "contains invalid characters" unless username.each_char.all? { |char| char.ascii_alphanumeric? || char.in?('_', '.', '-', '~') }
      messages << "must be unique" unless (accounts = Account.where(username: username)).empty? || accounts.all? { |account| account.id == self.id }
      errors["username"] = messages unless messages.empty?
    end
    if (password = @password)
      messages = [] of String
      messages << "is too short" unless password.size >= 6
      messages << "is weak" unless password =~ /[^a-zA-Z0-9]/ && password =~ /[a-zA-Z]/ && password =~ /[0-9]/
      errors["password"] = messages unless messages.empty?
    end
  end

  def before_save
    if changed?(:actor)
      clear_changed!(:actor)
      if (actor = self.actor?) && actor.pem_public_key.nil? && actor.pem_private_key.nil?
        keypair = OpenSSL::RSA.generate(self.size, 17)
        actor.pem_public_key = keypair.public_key.to_pem
        actor.pem_private_key = keypair.to_pem
      end
    end
  end

  def after_save
    @password = nil
  end

  @[Persistent]
  property language : String?
  validates(language) do
    return "cannot be blank" unless language.presence
    return "is unsupported" unless check_language?(language)
  end

  @[Persistent]
  property timezone : String { "" }
  validates(timezone) { "is unsupported" unless check_timezone?(timezone) }

  @[Persistent]
  property auto_approve_followers : Bool { false }

  @[Persistent]
  property auto_follow_back : Bool { false }

  @[Persistent]
  property manually_approve_quotes : Bool { true }

  @[Persistent]
  property default_editor : String { "text/html; editor=trix" }
  validates(default_editor) { "is not a valid editor" unless default_editor.in?("text/html; editor=trix", "text/markdown") }

  @[Persistent]
  property pinned_collections : Hash(String, String) do
    {
      "Bookmarks" => Utils::Paths.actor_bookmarks_path(self).to_s,
      "Followers" => Utils::Paths.actor_followers_path(self).to_s,
      "Following" => Utils::Paths.actor_following_path(self).to_s,
    }
  end
  validates(pinned_collections) do
    pinned_collections.each do |label, path|
      if label.blank?
        return "label cannot be blank"
      end
      normalized_path = URI.parse(path).normalize.path
      pinned_collections[label] = normalized_path
      if normalized_path.blank?
        return "path cannot be blank"
      elsif !normalized_path.starts_with?("/")
        return "path must be absolute"
      end
      is_hashtag = normalized_path.matches?(/^\/tags\/[^\/]+$/)
      is_thread = normalized_path.matches?(/^\/remote\/objects\/[^\/]+\/thread$/)
      is_collection = normalized_path.matches?(/^\/actors\/#{Regex.escape(username)}\/[^\/]+$/)
      is_feed = normalized_path.matches?(/^\/actors\/#{Regex.escape(username)}\/feeds\/[^\/]+$/)
      is_label = normalized_path.matches?(/^\/actors\/#{Regex.escape(username)}\/labels\/[^\/]+$/)
      is_actor = normalized_path.matches?(/^\/remote\/actors\/[^\/]+$/)
      unless is_hashtag || is_thread || is_collection || is_feed || is_label || is_actor
        return "path must be a supported collection"
      end
    rescue URI::Error
      return "is not valid"
    end
  end

  @[Persistent]
  property feed_order : Array(String) { [] of String }

  @[Persistent]
  property timeline_feed : String?
  validates(timeline_feed) do
    if changed?(:timeline_feed) && (slug = timeline_feed)
      "is not a published feed" unless (actor = actor?) && Feed.find?(actor, slug)
    end
  end

  @[Persistent]
  property iri : String { "" }

  belongs_to actor, class_name: ActivityPub::Actor, foreign_key: iri, primary_key: iri

  has_many sessions

  has_many oauth_access_tokens, class_name: OAuth2::Provider::AccessToken

  has_many last_times

  # Revokes all access to this account.
  #
  # NOTE: Pending OAuth authorization codes are not revoked.
  #
  def revoke_access
    # access tokens must go first. a request that uses a valid access token creates a new session.
    self.class.exec("DELETE FROM oauth_access_tokens WHERE account_id = ?", id)
    self.class.exec("DELETE FROM sessions WHERE account_id = ?", id)
  end

  private LAST_TIMELINE_CHECKED_AT      = "last_timeline_checked_at"
  private LAST_NOTIFICATIONS_CHECKED_AT = "last_notifications_checked_at"

  def last_timeline_checked_at
    LastTime.find?(account: self, name: LAST_TIMELINE_CHECKED_AT).try(&.timestamp) ||
      Time::UNIX_EPOCH
  end

  def last_notifications_checked_at
    LastTime.find?(account: self, name: LAST_NOTIFICATIONS_CHECKED_AT).try(&.timestamp) ||
      Time::UNIX_EPOCH
  end

  def update_last_timeline_checked_at(time = Time.utc)
    last_time = LastTime.find?(account: self, name: LAST_TIMELINE_CHECKED_AT) ||
                LastTime.new(account: self, name: LAST_TIMELINE_CHECKED_AT)
    last_time.assign(timestamp: time).save
    self
  end

  def update_last_notifications_checked_at(time = Time.utc)
    last_time = LastTime.find?(account: self, name: LAST_NOTIFICATIONS_CHECKED_AT) ||
                LastTime.new(account: self, name: LAST_NOTIFICATIONS_CHECKED_AT)
    last_time.assign(timestamp: time).save
    self
  end

  # Returns count of monthly active accounts (accounts with any
  # activity in the last 30 days).
  #
  def self.monthly_active_accounts_count
    query = <<-QUERY
        SELECT COUNT(DISTINCT a.id)
          FROM accounts AS a
          JOIN activities AS t
            ON t.actor_iri = a.iri
         WHERE t.published >= ?
           AND t.undone_at IS NULL
    QUERY
    Account.scalar(query, 30.days.ago).as(Int64)
  end
end
