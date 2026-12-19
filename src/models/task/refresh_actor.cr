require "../task"
require "../activity_pub/actor"
require "../activity_pub/object"
require "../activity_pub/collection"
require "../relationship/content/pin"

class Task
  class RefreshActor < Task
    Log = ::Log.for(self)

    private EXISTS_QUERY = "subject_iri = ? AND complete = 0 AND backtrace IS NULL"

    belongs_to source, class_name: ActivityPub::Actor, foreign_key: source_iri, primary_key: iri
    validates(source) { "missing: #{source_iri}" unless source? }

    belongs_to actor, class_name: ActivityPub::Actor, foreign_key: subject_iri, primary_key: iri
    validates(actor) do
      if actor?.nil?
        "missing: #{subject_iri}"
      elsif actor.local?
        "local: #{subject_iri}"
      elsif self.class.where(EXISTS_QUERY, subject_iri).any? { |instance| instance.id != self.id && instance.sync_featured_collection == sync_featured_collection }
        "scheduled: #{subject_iri}"
      end
    end

    class Failure
      include JSON::Serializable

      property description : String

      property timestamp : Time

      def initialize(@description, @timestamp = Time.utc)
      end
    end

    @[Persistent]
    @[Insignificant]
    property failures : Array(Failure) { [] of Failure }

    class State
      include JSON::Serializable

      property sync_featured_collection : Bool

      def initialize(@sync_featured_collection = true)
      end
    end

    @[Persistent]
    @[Insignificant]
    property state : State { State.new }

    @[Assignable]
    @sync_featured_collection : Bool?

    def sync_featured_collection
      state.sync_featured_collection
    end

    def sync_featured_collection=(sync_featured_collection : Bool)
      state.sync_featured_collection = sync_featured_collection
    end

    def perform
      return if source(include_deleted: true).deleted?
      return if actor(include_deleted: true).deleted?
      instance =
        begin
          ActivityPub::Actor.dereference(source, actor.iri, ignore_cached: true, deadline: nil)
        rescue Ktistec::Network::TransientError
          nil
        rescue Ktistec::Network::PermanentError | Ktistec::Model::NotFound | Ktistec::JSON_LD::Error | JSON::ParseException | NotImplementedError
          actor.down!
          nil
        end
      if instance
        instance.save.verify_handle!
        instance.up!
        sync_featured_collection(instance) if sync_featured_collection
        Ktistec::Topic{"/actor/refresh"}.notify_subscribers(actor.id.to_s)
      else
        message = "failed to dereference #{actor.iri}"
        failures << Failure.new(message)
        Log.debug { message }
      end
      Ktistec::Topic{"/actor/#{actor.id}/refresh"}.notify_subscribers if sync_featured_collection
    end

    private def sync_featured_collection(actor)
      unless actor.local?
        if (featured = actor.featured)
          if (collection = ActivityPub::Collection.dereference?(source, featured))
            if (object_iris = collection.all_item_iris(source))
              update_pins(actor, object_iris)
            end
          end
        end
      end
    end

    private def update_pins(actor, new_iris)
      new_iris_set = new_iris.to_set
      current_pins = Relationship::Content::Pin.where(actor: actor)
      current_iris_set = current_pins.map(&.to_iri).to_set
      current_pins.each do |pin|
        pin.destroy unless new_iris_set.includes?(pin.to_iri)
      end
      (new_iris_set - current_iris_set).each do |object_iri|
        if (object = ActivityPub::Object.dereference?(source, object_iri))
          pin = Relationship::Content::Pin.new(actor: actor, object: object)
          pin.save if pin.valid? # saves the object, too
        end
      end
    end
  end
end
