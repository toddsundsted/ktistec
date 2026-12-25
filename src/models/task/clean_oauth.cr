require "../task"
require "./mixins/singleton"

class Task
  # Cleans up OAuth data.
  #
  # Deletes expired access tokens.
  #
  class CleanOauth < Task
    include Singleton

    Log = ::Log.for(self)

    def perform
      Log.info { "Starting OAuth cleanup" }
      cleanup_expired_tokens
    ensure
      # ±30 minutes on 1 day = 1800 seconds / 86400 seconds ≈ 0.0208 (2.08%)
      self.next_attempt_at = randomized_next_attempt_at(1.day, randomization_percentage: 0.0208)
    end

    private def cleanup_expired_tokens
      result = Ktistec.database.exec(
        <<-SQL
        DELETE FROM oauth_access_tokens
         WHERE expires_at < datetime('now')
        SQL
      )
      deleted_count = result.rows_affected.to_i
      Log.info { "Deleted #{deleted_count} expired access tokens" }
      deleted_count
    end
  end
end
