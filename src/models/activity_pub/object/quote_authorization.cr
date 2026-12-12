require "../object"
require "../../quote_decision"
require "../../../framework/util"

class ActivityPub::Object
  class QuoteAuthorization < ActivityPub::Object
    has_one quote_decision, foreign_key: quote_authorization_iri, primary_key: iri, inverse_of: quote_authorization

    # Every quote authorization is special, so lookups made through
    # this class always include special objects.
    #
    def self.conditions(*terms, options : Hash(String, Any)? = nil, **options_) forall Any
      super(*terms, **options_.merge(include_special: true), options: options)
    end

    def before_save
      super
      self.special ||= "quote_authorization"
    end

    # Validates this quote authorization.
    #
    # Returns `true` if this quote authorization correctly authorizes
    # `quoting_object` to quote `quoted_object`, `false` otherwise.
    #
    def valid_for?(quoting_object : ActivityPub::Object, quoted_object : ActivityPub::Object) : Bool
      return false unless (quote_decision = quote_decision?)
      return false unless (author_iri = attributed_to_iri)
      quote_decision.decision == "accept" &&
        quote_decision.interacting_object_iri == quoting_object.iri &&
        quote_decision.interaction_target_iri == quoted_object.iri &&
        author_iri == quoted_object.attributed_to_iri &&
        Ktistec::Util.same_origin?(iri, author_iri)
    end

    def self.map(json, **options)
      json = json.is_a?(String | IO) ? Ktistec::JSON_LD.expand(JSON.parse(json)) : json

      interacting_object_iri = Ktistec::JSON_LD.dig_id?(json, "https://gotosocial.org/ns#interactingObject")
      interaction_target_iri = Ktistec::JSON_LD.dig_id?(json, "https://gotosocial.org/ns#interactionTarget")

      super(json, **options).merge({
        "quote_decision" => QuoteDecision.new(
          interacting_object_iri: interacting_object_iri,
          interaction_target_iri: interaction_target_iri,
          decision: "accept",
        ),
      })
    end
  end
end
