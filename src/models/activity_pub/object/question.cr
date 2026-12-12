require "../object"
require "./note"
require "../../poll"

class ActivityPub::Object
  class Question < ActivityPub::Object
    has_one poll, foreign_key: question_iri, primary_key: iri, inverse_of: question

    # Returns the editor types supported for Question objects.
    #
    def supported_editors
      editors = super
      editors << EditorType::Poll unless editors.includes?(EditorType::Poll)
      editors
    end

    def votes : Array(ActivityPub::Object::Note)
      ActivityPub::Object::Note.where(
        "in_reply_to_iri = ? AND special = 'vote' ORDER BY id ASC",
        self.iri,
        include_special: true,
      )
    end

    def votes_by(actor : ActivityPub::Actor) : Array(ActivityPub::Object::Note)
      ActivityPub::Object::Note.where(
        "in_reply_to_iri = ? AND attributed_to_iri = ? AND special = 'vote' ORDER BY id ASC",
        self.iri,
        actor.iri,
        include_special: true,
      )
    end

    def voted_by?(actor : ActivityPub::Actor) : Bool
      !votes_by(actor).empty?
    end

    def options_by(actor : ActivityPub::Actor) : Array(String)
      votes_by(actor).compact_map(&.name)
    end

    # Returns `true` if the vote is acceptable.
    #
    # Implements the checks in FEP-9967 ("Receiving a vote").
    #
    def accepts_vote?(vote : ActivityPub::Object::Note) : Bool
      return false unless (actor = vote.attributed_to?)
      return false unless addressed?(actor)
      return false unless (poll = self.poll?)
      return false if poll.expired?
      if poll.multiple_choice
        return false if options_by(actor).includes?(vote.name)
      else
        return false if voted_by?(actor)
      end
      true
    end

    def voters : Array(ActivityPub::Actor)
      query = <<-QUERY
          SELECT #{Actor.columns(prefix: "a")}
            FROM actors AS a
            JOIN objects AS o
              ON o.attributed_to_iri = a.iri
           WHERE o.type = '#{ActivityPub::Object::Note}'
             AND o.in_reply_to_iri = ?
             AND o.special = 'vote'
        ORDER BY o.id ASC
      QUERY
      Actor.query_all(query, iri).uniq
    end

    def self.map(json, **options)
      json = json.is_a?(String | IO) ? Ktistec::JSON_LD.expand(JSON.parse(json)) : json

      one_of = json.dig?("https://www.w3.org/ns/activitystreams#oneOf")
      any_of = json.dig?("https://www.w3.org/ns/activitystreams#anyOf")

      multiple_choice = !!any_of

      poll_options =
        if one_of || any_of
          Ktistec::JSON_LD.dig_values?(json, multiple_choice ? "https://www.w3.org/ns/activitystreams#anyOf" : "https://www.w3.org/ns/activitystreams#oneOf") do |option|
            name = ActivityPub.dig_text?(option, "https://www.w3.org/ns/activitystreams#name")
            votes_count = Ktistec::JSON_LD.dig?(option, "https://www.w3.org/ns/activitystreams#replies", "https://www.w3.org/ns/activitystreams#totalItems", as: Int32) || 0
            Poll::Option.new(name, votes_count) if name
          end
        end || [] of Poll::Option

      super(json, **options).merge({
        "poll" => Poll.new(
          options: poll_options,
          multiple_choice: multiple_choice,
          voters_count: Ktistec::JSON_LD.dig?(json, "http://joinmastodon.org/ns#votersCount", as: Int32),
          closed_at: parse_closed_at(json),
        ),
      })
    end

    private def self.parse_closed_at(json)
      Ktistec::JSON_LD.dig_time?(json, "https://www.w3.org/ns/activitystreams#closed") ||
        Ktistec::JSON_LD.dig_time?(json, "https://www.w3.org/ns/activitystreams#endTime")
    end
  end
end
