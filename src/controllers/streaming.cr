require "../framework/controller"
require "../framework/topic"

require "./deck"
require "./feeds"
require "../rules/feeds"
require "../models/feed"
require "../models/relationship/content/follow/hashtag"
require "../models/relationship/content/follow/thread"
require "../models/relationship/content/notification/follow/hashtag"
require "../models/relationship/content/notification/follow/mention"
require "../models/relationship/content/notification/follow/thread"
require "../models/relationship/content/notification/poll/expiry"
require "../models/task/fetch/hashtag"
require "../models/task/fetch/thread"

Ktistec::Topic.configure_debounce(/\/actors\/[^\/]+\/notifications$/, 1.second)

Ktistec::Topic.configure_debounce(/\/actors\/[^\/]+\/feeds\/[^\/]+$/, 1.second)

class StreamingController
  include Ktistec::Controller

  Log = ::Log.for("streaming")

  macro stop
    raise Ktistec::Topic::Stop.new
  end

  # Turbo Stream Action helpers

  # Renders action to replace the actor icon.
  #
  def self.replace_actor_icon(io, id)
    actor = ActivityPub::Actor.find(id)
    # mark the icon "refreshed" so that refresh can only be attempted once
    body = Ktistec::ViewHelper.actor_icon(actor, "ui avatar image", refreshed: true).to_s
    stream_replace(io, selector: "img[data-actor-id='#{actor.id}']", body: body)
  end

  # Renders action to replace the notifications count.
  #
  def self.replace_notifications_label(io, account)
    count, color, tooltip = Ktistec::ViewHelper.notification_count_and_color(account.actor, account.last_notifications_checked_at)
    body =
      if count > 0
        title = tooltip ? %Q|title="#{tooltip}"| : ""
        %Q|<span class="ui mini transitional horizontal circular label #{color}" #{title}>#{count}</span>|
      else
        %Q|<span class="invisible label"></span>|
      end
    stream_replace(io, selector: ".ui.menu .mobile-menu-toggle .label", body: body)
    stream_replace(io, selector: ".ui.menu .item.notifications .label", body: body)
  end

  # Renders action to replace the refresh posts message.
  #
  def self.replace_refresh_posts_message(io, id = false, path = Utils::Paths.current_page_path)
    body = render "src/views/partials/refresh-posts.html.slang"
    stream_replace(io, target: "refresh-posts-message", body: body, id: id)
  end

  # Renders action to replace a deck pane's refresh slot.
  #
  def self.replace_pane_refresh(io, actor, feed, id = false)
    body = render "src/views/deck/refresh.html.slang"
    stream_replace(io, target: "feed-#{feed.id}-refresh", body: body, id: id)
  end

  # Renders action to replace a feed's preview.
  #
  def self.replace_feed_preview(io, env, feed)
    contents = feed.contents(limit: FeedsController.match_limit) # ameba:disable Lint/UselessAssign
    body = render "src/views/feeds/preview.html.slang"
    stream_replace(io, target: "feed_preview", body: body)
  end

  # Limits the number of long-lived connections.
  #
  # Limits the number of long-lived connections by maintaining a pool
  # of connections. When the pool is full, adding a new connection
  # closes the oldest connection.
  #
  # A "connection" is any subclass of `IO`.
  #
  class ConnectionPool
    # Returns the capacity of the pool.
    #
    getter capacity : Int32

    def initialize(@capacity)
      @connections = Array(IO).new(capacity)
    end

    # Returns the number of connections in the pool.
    #
    def size
      @connections.size
    end

    # Returns `true` if there are no connections in the pool.
    #
    def empty?
      @connections.empty?
    end

    # Pushes `connection` into the pool.
    #
    # If the pool is at capacity, the oldest connection is closed,
    # removed from the pool, and returned.
    #
    def push(connection)
      oldest = @connections.shift if size >= capacity
      @connections << connection
      oldest.close unless oldest.nil? || oldest.closed?
      oldest
    end

    # Removes `connection` from the pool.
    #
    # Does nothing if the pool does not include `connection`.
    #
    def delete(connection) : Nil
      @connections.delete(connection)
    end

    # Returns `true` if the pool includes `connection`.
    #
    def includes?(connection)
      @connections.includes?(connection)
    end
  end

  # ensure there are no more than five long-lived connections handling
  # subscriptions "per browser", which is here implemented as "per
  # session". this helps limit blocking and ensures that ktistec never
  # runs out of file descriptors/sockets (we hit 1024 simultaneous
  # connections once, while testing at epiktistes.com -- poor thing
  # couldn't even connect to the database).

  @@sessions_pools = Hash(Int64, ConnectionPool).new { |h, k| h[k] = ConnectionPool.new(5) }

  # Returns the connection pool for the session.
  #
  private def self.connection_pool(session : Session) : ConnectionPool
    @@sessions_pools[session.id!]
  end

  # Releases a connection from the session's connection pool.
  #
  # Removes the pool if it is empty.
  #
  private def self.release_connection(session : Session, connection : IO) : Nil
    if (pool = @@sessions_pools[session.id!]?)
      pool.delete(connection)
      @@sessions_pools.delete(session.id!) if pool.empty?
    end
  end

  # Kemal serves HEAD with the GET handler but discards the body, so
  # writes never fail and a subscription would never end. Respond
  # with the headers only.
  #
  private macro subscribe(*subjects, &block)
    next if env.request.method == "HEAD"
    %connection = env.response.@io
    Ktistec::Topic{{{subjects.splat}}}.tap do |%topic|
      connection_pool(env.session).push(%connection)
      %topic.subscribe(timeout: 1.minute) do |{{block.args.join(",").id}}|
        # the user may have been logged out since the last update. `env`
        # remembers its session, so use a new context to check again.
        stop unless HTTP::Server::Context.new(env.request, env.response).account?
        if {{block.args.first.id}}
          Log.with_context(topic_id: %topic.object_id) do
            {{block.body}}
          end
        else # timeout
          stream_no_op(env.response)
        end
      rescue HTTP::Server::ClientError | IO::Error
        stop
      end
    ensure
      release_connection(env.session, %connection)
    end
  end

  get "/stream/everything" do |env|
    setup_response(env)
    subscribe "/actor/refresh", everything_path.to_s do |subject, values|
      values.each do |value|
        case subject
        when "/actor/refresh"
          if (id = value.to_i64?)
            replace_actor_icon(env.response, id)
          end
        else
          stream_refresh(env.response)
        end
      end
    end
  end

  get "/stream/mentions/:mention" do |env|
    mention = env.params.url["mention"]
    if Tag::Mention.all_objects_count(mention) < 1
      not_found
    end
    href = Tag::Mention.dominant_href(mention)
    setup_response(env)
    subscribe "/actor/refresh", mention_path(mention).to_s do |subject, values|
      values.each do |value|
        case subject
        when "/actor/refresh"
          if (id = value.to_i64?)
            replace_actor_icon(env.response, id)
          end
        else
          follow = href ? Relationship::Content::Follow::Mention.find?(actor: env.account.actor, href: href) : nil
          count = Tag::Mention.all_objects_count(mention)
          body = String.build { |io| mention_page_mention_banner(env, mention, follow, count, io) }
          stream_replace(env.response, target: "mention_page_mention_banner", body: body)
          unless value.blank?
            replace_refresh_posts_message(env.response)
          end
        end
      end
    end
  end

  get "/stream/tags/:hashtag" do |env|
    hashtag = env.params.url["hashtag"]
    if Tag::Hashtag.all_objects_count(hashtag) < 1
      not_found
    end
    setup_response(env)
    subscribe "/actor/refresh", hashtag_path(hashtag).to_s do |subject, values|
      values.each do |value|
        case subject
        when "/actor/refresh"
          if (id = value.to_i64?)
            replace_actor_icon(env.response, id)
          end
        else
          task = Task::Fetch::Hashtag.find?(source: env.account.actor, name: hashtag)
          follow = Relationship::Content::Follow::Hashtag.find?(actor: env.account.actor, name: hashtag)
          count = Tag::Hashtag.all_objects_count(hashtag)
          body = String.build { |io| tag_page_tag_controls(env, hashtag, task, follow, count, io) }
          stream_replace(env.response, target: "tag_page_tag_controls", body: body)
          unless value.blank?
            replace_refresh_posts_message(env.response)
          end
        end
      end
    end
  end

  get "/stream/objects/:id" do |env|
    id = id_param(env)
    unless ActivityPub::Object.find?(id, include_deleted: true)
      not_found
    end
    setup_response(env)
    subscribe "/actor/refresh" do |subject, values|
      values.each do |value|
        case subject
        when "/actor/refresh"
          if (id = value.to_i64?)
            replace_actor_icon(env.response, id)
          end
        end
      end
    end
  end

  get "/stream/objects/:id/thread" do |env|
    id = id_param(env)
    unless (object = ActivityPub::Object.find?(id, include_deleted: true))
      not_found
    end
    setup_response(env)
    subscribe "/actor/refresh", object.thread! do |subject, values|
      values.each do |value|
        case subject
        when "/actor/refresh"
          if (id = value.to_i64?)
            replace_actor_icon(env.response, id)
          end
        else
          thread = object.thread(for_actor: env.account.actor)
          task = Task::Fetch::Thread.find?(source: env.account.actor, thread: thread.first.thread)
          follow = Relationship::Content::Follow::Thread.find?(actor: env.account.actor, thread: thread.first.thread)
          body = String.build { |io| thread_page_thread_controls(env, thread, task, follow, io) }
          stream_replace(env.response, target: "thread_page_thread_controls", body: body)
          unless value.blank?
            replace_refresh_posts_message(env.response)
          end
        end
      end
    end
  end

  get "/stream/actors/:id" do |env|
    id = id_param(env)
    unless (actor = ActivityPub::Actor.find?(id))
      not_found
    end
    setup_response(env)
    subscribe "/actor/refresh", "/actor/#{actor.id}/refresh" do |subject, values|
      values.each do |value|
        case subject
        when "/actor/refresh"
          if (actor_id = value.to_i64?)
            replace_actor_icon(env.response, actor_id)
          end
        else
          stream_refresh(env.response)
        end
      end
    end
  end

  get "/stream/actor/homepage" do |env|
    setup_response(env)
    if env.request.headers["Last-Event-ID"]? =~ /^(\d+):(\d+)$/ && (seconds = $1.to_i?) && (count = $2.to_i?)
      since = Time.unix(seconds)
      first_count = count
      if (count = timeline_count(env, since)) > first_count
        Log.trace { "header - since: #{since} first_count: #{first_count} count: #{count}" }
        first_count = count
        id = "#{since.to_unix}:#{first_count}"
        replace_refresh_posts_message(env.response, id)
      else
        Log.trace { "header - since: #{since} first_count: #{first_count}" }
      end
    else
      since = Time.utc
      first_count = timeline_count(env, since)
      Log.trace { "initial - since: #{since} first_count: #{first_count}" }
      id = "#{since.to_unix}:#{first_count}"
      stream_no_op(env.response, id)
    end
    subscribe "/actor/refresh", "#{actor_path(env.account.actor)}/notifications", "#{actor_path(env.account.actor)}/timeline" do |subject, values|
      values.each do |value|
        case subject
        when "/actor/refresh"
          if (id = value.to_i64?)
            replace_actor_icon(env.response, id)
          end
        when "#{actor_path(env.account.actor)}/notifications"
          replace_notifications_label(env.response, env.account)
        when "#{actor_path(env.account.actor)}/timeline"
          if (count = timeline_count(env, since)) > first_count
            Log.trace { "next - since: #{since} first_count: #{first_count} count: #{count}" }
            first_count = count
            id = "#{since.to_unix}:#{first_count}"
            replace_refresh_posts_message(env.response, id)
          end
        end
      end
    end
  end

  private def self.timeline_count(env, since)
    filters = env.params.query.fetch_all("filters")
    actor = env.account.actor
    if filters.includes?("no-shares") && filters.includes?("no-replies")
      actor.timeline(since: since, inclusion: [Relationship::Content::Timeline::Create], exclude_replies: true)
    elsif filters.includes?("no-shares")
      actor.timeline(since: since, inclusion: [Relationship::Content::Timeline::Create])
    elsif filters.includes?("no-replies")
      actor.timeline(since: since, exclude_replies: true)
    else
      actor.timeline(since: since)
    end
  end

  get "/stream/actor/deck" do |env|
    setup_response(env)

    actor = env.account.actor
    feeds = DeckController.panes_for(env.account)
    panes = feeds.to_h { |feed| {Rules::Feeds.view_for(feed).subjects(env.account.username).first, feed} }

    baselines = open_deck(env.response, actor, feeds, env.request.headers["Last-Event-ID"]?)

    subscribe "/actor/refresh", panes.keys do |subject, values|
      values.each do |value|
        case subject
        when "/actor/refresh"
          if (id = value.to_i64?)
            replace_actor_icon(env.response, id)
          end
        else
          if (name = subject) && (feed = panes[name]?)
            advance_pane(env.response, actor, feed, baselines)
          end
        end
      end
    end
  end

  def self.encode_baselines(baselines : Hash(Int64, Int64)) : String
    baselines.map { |feed_id, position| "#{feed_id}:#{position}" }.join(",")
  end

  def self.decode_baselines(value : String) : Hash(Int64, Int64)
    value.split(',').each_with_object(Hash(Int64, Int64).new) do |pair, baselines|
      key, _, val = pair.partition(':')
      if (feed_id = key.to_i64?) && (position = val.to_i64?)
        baselines[feed_id] = position
      end
    end
  end

  def self.pane_advanced?(feed : Feed, baseline : Int64?) : Int64?
    if (newest = feed.stats.newest)
      position = newest.to_unix_ms
      position if baseline.nil? || position > baseline
    end
  end

  private def self.advance_pane(io, actor, feed, baselines) : Nil
    if (position = pane_advanced?(feed, baselines[feed.id.not_nil!]?))
      baselines[feed.id.not_nil!] = position
      Log.trace { "advance - feed: #{feed.id} position: #{position}" }
      replace_pane_refresh(io, actor, feed, encode_baselines(baselines))
    end
  end

  private def self.seed_baselines(feeds : Array(Feed)) : Hash(Int64, Int64)
    feeds.each_with_object(Hash(Int64, Int64).new) do |feed, baselines|
      baselines[feed.id.not_nil!] = pane_advanced?(feed, nil) || 0_i64
    end
  end

  def self.open_deck(io, actor, feeds : Array(Feed), resume : String?) : Hash(Int64, Int64)
    if resume
      baselines = decode_baselines(resume)
      feeds.each { |feed| advance_pane(io, actor, feed, baselines) }
      baselines
    else
      seed_baselines(feeds).tap do |seeded|
        Log.trace { "initial - baselines: #{seeded}" }
        stream_no_op(io, encode_baselines(seeded))
      end
    end
  end

  get "/stream/feeds/:id" do |env|
    actor = env.account.actor
    slug = env.params.url["id"]
    unless (feed = Feed.find?(actor, slug))
      not_found
    end
    setup_response(env)
    baseline = open_feed(env.response, feed, env.request.headers["Last-Event-ID"]?)
    subscribe "/actor/refresh", "#{actor_path(actor)}/notifications", Rules::Feeds.view_for(feed).subjects(env.account.username).first do |subject, values|
      values.each do |value|
        case subject
        when "/actor/refresh"
          if (id = value.to_i64?)
            replace_actor_icon(env.response, id)
          end
        when "#{actor_path(actor)}/notifications"
          replace_notifications_label(env.response, env.account)
        else
          # an edit replaces the feed's row, so look it up again
          if (current = Feed.find?(actor, slug))
            baseline = advance_feed(env.response, current, baseline)
          end
        end
      end
    end
  end

  private def self.advance_feed(io, feed : Feed, baseline : Int64) : Int64
    if (position = pane_advanced?(feed, baseline))
      Log.trace { "advance - feed: #{feed.id} position: #{position}" }
      replace_refresh_posts_message(io, position.to_s)
      position
    else
      baseline
    end
  end

  def self.open_feed(io, feed : Feed, resume : String?) : Int64
    if resume && (baseline = resume.to_i64?)
      advance_feed(io, feed, baseline)
    else
      (pane_advanced?(feed, nil) || 0_i64).tap do |seeded|
        Log.trace { "initial - feed: #{feed.id} baseline: #{seeded}" }
        stream_no_op(io, seeded.to_s)
      end
    end
  end

  get "/stream/feeds/:id/preview" do |env|
    id = id_param(env)
    unless (feed = Feed.find?(id)) && feed.owner_iri == env.account.actor.iri
      not_found
    end
    setup_response(env)
    replace_feed_preview(env.response, env, feed)
    subscribe "/actor/refresh", Rules::Feeds.view_for(feed).subjects(env.account.username).first do |subject, values|
      values.each do |value|
        case subject
        when "/actor/refresh"
          if (id = value.to_i64?)
            replace_actor_icon(env.response, id)
          end
        else
          replace_feed_preview(env.response, env, feed)
        end
      end
    end
  end

  def self.setup_response(env : HTTP::Server::Context)
    response = env.response
    response.content_type = "text/event-stream"
    response.headers["Cache-Control"] = "no-cache"
    response.headers["X-Accel-Buffering"] = "no"
    # call `upgrade` to write the headers to the output now. Kemal
    # writes the headers of a HEAD response when it closes it.
    unless env.request.method == "HEAD"
      response.upgrade { }
      response.flush
    end
  end

  # Sends a no-op action.
  #
  def self.stream_no_op(io, id = false)
    stream_action(io, nil, "no-op", nil, nil, id)
  end

  {% for action in %w(append prepend replace update remove before after morph refresh) %}
    def self.stream_{{action.id}}(io, body = nil, target = nil, selector = nil, id = false)
      stream_action(io, body, {{action}}, target, selector, id)
    end
  {% end %}

  def self.stream_action(io : IO, body : String?, action : String, target : String?, selector : String?, id : String | Bool | Nil = false)
    String.build do |str|
      if target && !selector
        str << %Q|<turbo-stream action="#{action}" target="#{target}">|
      elsif selector && !target
        str << %Q|<turbo-stream action="#{action}" targets="#{selector}">|
      else
        str << %Q|<turbo-stream action="#{action}">|
      end
      if body
        str << "<template>"
        str << body
        str << "</template>"
      end
      str << "</turbo-stream>"
    end.scrub.split(/\r\n|\r|\n/).each do |line|
      io.puts "data: #{line}"
    end

    if id.nil?
      io.puts "id"
    elsif id.is_a?(String)
      io.puts "id: #{id}"
    end

    io.puts
    io.flush
  end
end

module ActivityPub
  class Object
    def after_create
      Ktistec::Topic{Ktistec::ViewHelper.everything_path.to_s}.notify_subscribers
    end

    # updates the `subject` based on the `thread` when an object is
    # saved.

    def after_save
      previous_def
      Ktistec::Topic.rename_subject(self.iri, self.thread)
    end
  end
end
