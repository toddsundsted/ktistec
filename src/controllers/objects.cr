require "../framework/controller"
require "../models/activity_pub/activity/quote_request"
require "../models/relationship/content/bookmark"
require "../models/relationship/content/pin"
require "../models/relationship/content/follow/thread"
require "../models/task/deliver_delayed_object"
require "../models/task/fetch/thread"
require "../models/translation"
require "../services/object_factory"
require "../services/outbox_activity_processor"
require "../services/quote_post_releaser"

class ObjectsController
  include Ktistec::Controller

  skip_auth ["/objects/:id", "/objects/:id/replies", "/objects/:id/thread"], GET

  # Authorizes object access.
  #
  # Returns the object if the user is authorized to view it, `nil`
  # otherwise.
  #
  private def self.get_object(env, iri_or_id, **toggles)
    if (object = ActivityPub::Object.find?(iri_or_id, **toggles, include_deleted: true))
      if (object.visible && !object.draft?) ||
         ((account = env.account?) &&
         (account.actor == object.attributed_to? || account.actor.in_inbox?(object)))
        object
      end
    end
  end

  # Authorizes object access for editing.
  #
  # Returns the object if the user is authorized to edit it, `nil`
  # otherwise.
  #
  private def self.get_object_editable(env, iri_or_id)
    if (object = ActivityPub::Object.find?(iri_or_id))
      if (account = env.account?) && account.actor == object.attributed_to?
        object
      end
    end
  end

  # Authorizes object for approval/unapproval.
  #
  # Returns the object if the user is authorized to approve/unapprove
  # it, `nil` otherwise.
  #
  private def self.get_object_approvable(env, iri_or_id)
    if (object = ActivityPub::Object.find?(iri_or_id)) && object.in_reply_to?
      if (account = env.account?)
        thread = object.thread(for_actor: account.actor)
        if thread.first.attributed_to? == account.actor
          object
        end
      end
    end
  end

  post "/objects" do |env|
    params_hash = normalize_params(env.params.body.presence || env.params.json)
    result = ObjectFactory.build_from_params(params_hash, env.account.actor)
    object = result.object

    unless result.valid?
      if accepts_turbo_stream?
        unprocessable_entity "partials/editor", env: env, object: object, _operation: "replace", _method: "morph", _target: "editor"
      else
        unprocessable_entity "objects/new", env: env, object: object, recursive: false
      end
    end

    object.save

    if accepts_json?
      created object_path(object), "objects/object", env: env, object: object, recursive: false
    elsif accepts_turbo_stream?
      ok "partials/editor", env: env, object: object, _operation: "replace", _method: "morph", _target: "editor"
    else
      redirect edit_object_path(object)
    end
  end

  get "/objects/:id" do |env|
    # other servers can fetch special objects (e.g. quote authorizations) as JSON
    unless (object = get_object(env, iri_param(env), include_special: accepts_json?))
      not_found
    end

    redirect edit_object_path if object.draft?

    ok "objects/object", env: env, object: object, recursive: false
  end

  get "/objects/:id/replies" do |env|
    unless (object = get_object(env, iri_param(env, "/objects")))
      not_found
    end

    redirect edit_object_path if object.draft?

    replies = env.account? ? object.replies(for_actor: env.account.actor) : object.replies(approved_by: object.attributed_to)

    ok "objects/replies", env: env, object: object, replies: replies, recursive: false
  end

  get "/objects/:id/thread" do |env|
    unless (object = get_object(env, iri_param(env, "/objects")))
      not_found
    end

    redirect edit_object_path if object.draft?

    thread = env.account? ? object.thread(for_actor: env.account.actor) : object.thread(approved_by: object.attributed_to)

    ok "objects/thread", env: env, object: object, thread: thread, follow: nil, task: nil
  end

  get "/objects/:id/edit" do |env|
    unless (object = get_object_editable(env, iri_param(env, "/objects")))
      not_found
    end

    # if no editors are specified, inspect the object and redirect

    if env.params.query.fetch_all("editor").empty?
      params = env.params.query.dup
      if (source = object.source) && source.media_type.starts_with?("text/markdown")
        params.add("editor", "markdown")
      else
        params.add("editor", "rich-text")
      end
      if object.optional_properties?
        params.add("editor", "optional")
      end
      _object = object
      if _object.responds_to?(:poll?)
        params.add("editor", "poll")
      end
      unless params.empty?
        redirect "/objects/#{Utils::Paths.path_id_from_iri(object.iri)}/edit?#{params}"
      end
    end

    ok "objects/edit", env: env, object: object, recursive: false
  end

  post "/objects/:id" do |env|
    unless (object = get_object_editable(env, iri_param(env))) && object.draft?
      not_found
    end

    params_hash = normalize_params(env.params.body.presence || env.params.json)
    result = ObjectFactory.build_from_params(params_hash, env.account.actor, object)
    object = result.object

    unless result.valid?
      if accepts_turbo_stream?
        unprocessable_entity "partials/editor", env: env, object: object, _operation: "replace", _method: "morph", _target: "editor"
      else
        unprocessable_entity "objects/edit", env: env, object: object, recursive: false
      end
    end

    object.save

    if accepts_json?
      ok "objects/object", env: env, object: object, recursive: false
    elsif accepts_turbo_stream?
      ok "partials/editor", env: env, object: object, _operation: "replace", _method: "morph", _target: "editor"
    else
      redirect edit_object_path(object)
    end
  end

  delete "/objects/:id" do |env|
    unless (object = get_object_editable(env, iri_param(env))) && object.draft?
      not_found
    end

    object.destroy

    redirect back_path
  end

  get "/remote/objects/:id" do |env|
    unless (object = get_object(env, id_param(env)))
      not_found
    end

    ok "objects/object", env: env, object: object, recursive: false
  end

  get "/remote/objects/:id/thread" do |env|
    unless (object = get_object(env, id_param(env))) && !object.draft?
      not_found
    end

    thread = object.thread(for_actor: env.account.actor)

    follow = Relationship::Content::Follow::Thread.find?(actor: env.account.actor, thread: thread.first.thread)

    task = Task::Fetch::Thread.find?(source: env.account.actor, thread: thread.first.thread)

    ok "objects/thread", env: env, object: object, thread: thread, follow: follow, task: task
  end

  get "/remote/objects/:id/thread/analysis" do |env|
    unless (object = get_object(env, id_param(env))) && !object.draft?
      not_found
    end

    analysis = object.analyze_thread(for_actor: env.account.actor)

    ok "partials/thread_analysis", env: env, object: object, analysis: analysis
  end

  get "/remote/objects/:id/branch" do |env|
    unless (object = get_object(env, id_param(env))) && !object.draft?
      not_found
    end

    thread = object.descendants

    ok "objects/branch", env: env, object: object, thread: thread
  end

  get "/remote/objects/:id/page" do |env|
    unless (object = get_object(env, id_param(env))) && !object.draft?
      not_found
    end

    objects = object.self_replies

    ok "objects/page", env: env, object: object, objects: objects
  end

  get "/remote/objects/:id/reply" do |env|
    unless (object = get_object(env, id_param(env))) && !object.draft?
      not_found
    end

    ok "objects/reply", env: env, object: object
  end

  get "/remote/objects/:id/quote" do |env|
    unless (quoted = get_object(env, id_param(env))) && !quoted.draft? && quoted.visible
      not_found
    end

    object = ActivityPub::Object.new(
      iri: "#{host}/objects/quote",
      attributed_to: env.account.actor,
      quote: quoted,
    )

    ok "objects/quote", env: env, object: object, quoted: quoted
  end

  alias State = Task::DeliverDelayedObject::State

  post "/remote/objects/:id/quote" do |env|
    unless (quoted = get_object(env, id_param(env))) && !quoted.draft? && quoted.visible
      not_found
    end

    actor = env.account.actor

    params_hash = normalize_params(env.params.body.presence || env.params.json)
    draft =
      if (draft_iri = params_hash["object"]?.try(&.as?(String)))
        get_object_editable(env, draft_iri)
      end
    result = ObjectFactory.build_from_params(params_hash, actor, draft)
    object = result.object

    if draft
      if !draft.draft? || draft.quote_request?
        unprocessable_entity "objects/quote", env: env, object: object, quoted: quoted
      end
    end

    unless result.valid?
      if accepts_turbo_stream?
        unprocessable_entity "partials/editor", env: env, object: object, _operation: "replace", _method: "morph", _target: "editor"
      else
        unprocessable_entity "objects/quote", env: env, object: object, quoted: quoted
      end
    end

    object.save

    if quoted.attributed_to == object.attributed_to # self-quote
      now = Time.utc
      state = State.new(State::Reason::Scheduled, State::ScheduledContext.new(now))
      Task::DeliverDelayedObject.new(actor: actor, object: object, state: state).schedule(now)
    else
      iri = "#{host}/activities/#{Ktistec::Util.id}"
      quote_request = ActivityPub::Activity::QuoteRequest.new(iri: iri, actor: actor, object: quoted, instrument: object, to: [quoted.attributed_to_iri].compact).save
      OutboxActivityProcessor.process(env.account, quote_request)

      state = State.new(State::Reason::PendingQuoteAuthorization, State::PendingQuoteAuthorizationContext.new(quote_request.iri))
      Task::DeliverDelayedObject.new(actor: actor, object: object, state: state).save
    end

    if accepts_json?
      created object_path(object), "objects/object", env: env, object: object, recursive: false
    else
      redirect object_path(object)
    end
  end

  # Recovers the scope from the frame the client is navigating.
  #
  private def self.quote_frame_scope(env, object)
    suffix = "quote-#{object.id}"
    if (frame = env.request.headers["Turbo-Frame"]?) && frame.ends_with?("-#{suffix}")
      frame.rchop("-#{suffix}").presence
    end
  end

  get "/remote/objects/:id/fetch/quote" do |env|
    unless (object = get_object(env, id_param(env))) && !object.draft?
      not_found
    end

    if (quote = object.quote?(include_deleted: true) || object.quote?(env.account.actor, dereference: true))
      attributed_to = quote.attributed_to?(include_deleted: true) || quote.attributed_to?(env.account.actor, dereference: true)
    end

    object.save if quote && attributed_to

    if in_turbo_frame?
      ok "partials/object/content/quote", env: env, object: object, quote: quote, failed: !(quote && attributed_to), error_message: nil, show_quote: true, scope: quote_frame_scope(env, object)
    else
      redirect back_path
    end
  end

  get "/remote/objects/:id/fetch/quote-authorization" do |env|
    unless (object = get_object(env, id_param(env))) && !object.draft?
      not_found
    end

    error_message = nil

    if (quote = object.quote?) && object.attributed_to != quote.attributed_to && object.quote_authorization_iri
      if (quote_authorization = object.quote_authorization?(env.account.actor, dereference: true, include_special: true))
        if quote_authorization.valid_for?(object, quote)
          quote_authorization.save
        else
          error_message = "Quote authorization does not match."
        end
      else
        error_message = "Failed to fetch authorization."
      end
    end

    if in_turbo_frame?
      ok "partials/object/content/quote", env: env, object: object, quote: quote, failed: false, error_message: error_message, show_quote: true, scope: quote_frame_scope(env, object)
    else
      redirect back_path
    end
  end

  post "/objects/:id/quote/verify" do |env|
    unless (object = get_object_editable(env, iri_param(env, "/objects"))) && object.draft?
      not_found
    end

    unless (quote_request = object.quote_request?) && quote_request.status.authorization_unresolved? &&
           (authorization_iri = quote_request.accepted_authorization_iri)
      bad_request
    end

    if QuotePostReleaser.release(env.account.actor, quote_request, authorization_iri)
      redirect object_path(object)
    else
      object.errors["quote"] = ["could not be verified"]

      unprocessable_entity "objects/edit", env: env, object: object, recursive: false
    end
  end

  post "/remote/objects/:id/approve" do |env|
    actor = env.account.actor

    not_found unless (object = get_object_approvable(env, id_param(env)))

    redirect back_path if actor.approve(object)

    bad_request
  end

  post "/remote/objects/:id/unapprove" do |env|
    actor = env.account.actor

    not_found unless (object = get_object_approvable(env, id_param(env)))

    redirect back_path if actor.unapprove(object)

    bad_request
  end

  # MULTI_USER NOTE: block and unoperations set/clear a global
  # `blocked_at` timestamp that hides the object from ALL users. this
  # is a single-user design remnant. proper multi-user support would
  # require per-user blocking relationships.

  post "/remote/objects/:id/block" do |env|
    not_found unless (object = ActivityPub::Object.find?(id_param(env)))

    object.block!

    redirect back_path
  end

  post "/remote/objects/:id/unblock" do |env|
    not_found unless (object = ActivityPub::Object.find?(id_param(env)))

    object.unblock!

    redirect back_path
  end

  # NOTE: there is currently no standard property whose value
  # indicates that an object participates in a thread. mastodon uses
  # the `conversation` property. friendica uses `context`. others use
  # neither. in our implementation, following any object in a thread
  # follows the thread, which is indicated by a shared `thread`
  # property, which identifies the root of the thread and which is
  # updated when previously uncached parent objects are fetched.

  private macro set_up
    follow = nil
    task = nil
  end

  private macro check_thread
    unless (object = get_object(env, id_param(env))) && !object.draft?
      not_found
    end
    thread = object.thread(for_actor: env.account.actor)
    # lazily migrate objects and ensure the `thread` property is set
    thread.first.save.thread!
  end

  private macro find_or_new_follow
    follow = Relationship::Content::Follow::Thread.find_or_new(actor: env.account.actor, thread: thread.first.thread)
    follow.save if follow.new_record?
  end

  private macro find_or_new_task
    task = Task::Fetch::Thread.find_or_new(source: env.account.actor, thread: thread.first.thread)
    task.assign(backtrace: nil).schedule if task.runnable? || task.complete
  end

  private macro destroy_follow
    follow = Relationship::Content::Follow::Thread.find?(actor: env.account.actor, thread: thread.first.thread)
    follow.destroy if follow
  end

  private macro complete_task
    task = Task::Fetch::Thread.find?(source: env.account.actor, thread: thread.first.thread)
    task.complete! if task
  end

  private macro render_or_redirect
    if in_turbo_frame?
      ok "objects/thread", env: env, object: object, thread: thread, follow: follow, task: task
    else
      redirect back_path
    end
  end

  post "/remote/objects/:id/follow" do |env|
    set_up
    check_thread
    find_or_new_follow
    find_or_new_task
    render_or_redirect
  end

  post "/remote/objects/:id/unfollow" do |env|
    set_up
    check_thread
    destroy_follow
    complete_task
    render_or_redirect
  end

  post "/remote/objects/:id/bookmark" do |env|
    not_found unless (object = get_object(env, id_param(env))) && !object.draft?

    bookmark = Relationship::Content::Bookmark.find_or_new(actor: env.account.actor, object: object)
    bookmark.save if bookmark.new_record?

    if accepts_turbo_stream?
      turbo_stream_refresh
    else
      redirect back_path
    end
  end

  delete "/remote/objects/:id/bookmark" do |env|
    not_found unless (object = get_object(env, id_param(env))) && !object.draft?

    bookmark = Relationship::Content::Bookmark.find?(actor: env.account.actor, object: object)
    bookmark.destroy if bookmark

    if accepts_turbo_stream?
      turbo_stream_refresh
    else
      redirect back_path
    end
  end

  private def self.label_names(env)
    params = accepts?("text/html") ? env.params.body : env.params.json
    text = params["labels"].as(String)
    if text.valid_encoding?
      names = text.lines.map(&.lstrip { |char| char == '§' || char.whitespace? }.rstrip)
      names.reject(&.empty?).uniq!(&.downcase)
    end
  rescue KeyError | TypeCastError | Kemal::Exceptions::BadRequest
  end

  get "/remote/objects/:id/labels" do |env|
    not_found unless (object = get_object(env, id_param(env))) && !object.draft?

    labels = Tag::Label.where(owner: env.account.actor, subject: object).map(&.name)

    ok "objects/labels", env: env, object: object, labels: labels
  end

  post "/remote/objects/:id/labels" do |env|
    not_found unless (object = get_object(env, id_param(env))) && !object.draft?

    bad_request unless (names = label_names(env))

    Tag::Label.where(owner: env.account.actor, subject: object).each(&.destroy)

    names.each { |name| Tag::Label.new(owner: env.account.actor, subject: object, name: name).save }

    if accepts_json?
      ok "objects/labels", env: env, object: object, labels: names
    else
      redirect remote_object_path(object)
    end
  end

  post "/remote/objects/:id/pin" do |env|
    not_found unless (object = get_object(env, id_param(env))) && !object.draft?
    forbidden unless object.attributed_to == env.account.actor && object.visible

    pin = Relationship::Content::Pin.find_or_new(actor: env.account.actor, object: object)
    pin.save if pin.new_record?

    if accepts_turbo_stream?
      turbo_stream_refresh
    else
      redirect back_path
    end
  end

  delete "/remote/objects/:id/pin" do |env|
    not_found unless (object = get_object(env, id_param(env))) && !object.draft?
    forbidden unless object.attributed_to == env.account.actor

    pin = Relationship::Content::Pin.find?(actor: env.account.actor, object: object)
    pin.destroy if pin

    if accepts_turbo_stream?
      turbo_stream_refresh
    else
      redirect back_path
    end
  end

  post "/remote/objects/:id/fetch/start" do |env|
    set_up
    check_thread
    find_or_new_task
    render_or_redirect
  end

  post "/remote/objects/:id/fetch/cancel" do |env|
    set_up
    check_thread
    complete_task
    render_or_redirect
  end

  # MULTI_USER NOTE: translations are global (shared by all
  # users). this is a single-user remnant and known limitation -
  # proper multi-user support would permit per-user translations.

  post "/remote/objects/:id/translation/create" do |env|
    not_found unless (object = get_object(env, id_param(env)))

    object.translations.each(&.destroy)

    if (translator = Ktistec.translator)
      if (source = object.language) && (target = env.account.language)
        if source.split("-").first != target.split("-").first
          begin
            translations = translator.translate(object.name, object.summary, object.content, source, target)
            Translation.new(
              origin: object,
              name: translations[:name],
              summary: translations[:summary],
              content: translations[:content],
            ).save
          rescue KeyError
            # ignore
          end
        end
      end
    end

    redirect back_path
  end

  post "/remote/objects/:id/translation/clear" do |env|
    not_found unless (object = get_object(env, id_param(env)))

    object.translations.each(&.destroy)

    redirect back_path
  end
end
