module Learning
  # Stores a practice attempt and schedules the next review of its item.
  class Practice
    REVIEW_DAYS = [1, 1, 2, 4, 7, 14].freeze # by confidence, for solved attempts

    def self.record!(attempt)
      item = attempt.item
      item.with_lock do
        attempt.save!
        days = (attempt.outcome == "solved") ? REVIEW_DAYS[attempt.confidence] : 1
        item.update!(confidence: attempt.confidence, status: "review", review_on: Date.current + days)
      end
    end
  end
end
