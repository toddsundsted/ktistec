require "../task"
require "../task/mixins/transfer"

require "../activity_pub/activity"
require "../activity_pub/actor"
require "../activity_pub/collection"
require "../activity_pub/object"

class Task
  class Deliver < Task
    include Task::ConcurrentTask
    include Task::Transfer

    belongs_to sender, class_name: ActivityPub::Actor, foreign_key: source_iri, primary_key: iri
    validates(sender) { "missing: #{source_iri}" unless sender? }

    belongs_to activity, class_name: ActivityPub::Activity, foreign_key: subject_iri, primary_key: iri
    validates(activity) { "missing: #{subject_iri}" unless activity? }

    # an actor (and its keypair) can be used for signing as long as it
    # has pending deliveries to make.

    def sender
      @sender ||= ActivityPub::Actor.find(iri: source_iri, include_deleted: true)
    end

    def perform
      activity = self.activity(include_undone: true)
      return if activity.undone?
      transfer activity, from: sender
    end
  end
end
