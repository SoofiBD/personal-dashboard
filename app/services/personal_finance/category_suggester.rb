module PersonalFinance
  class CategorySuggester
    def self.call(user, note, kind: nil)
      query = note.to_s.strip.downcase
      return if query.length < 2

      transactions = Transaction.where(user: user)
      transactions = transactions.where(kind: kind.to_s) if kind.present?
      transactions.where.not(category_id: nil).where("LOWER(note) LIKE ?", "%#{ActiveRecord::Base.sanitize_sql_like(query)}%").group(:category_id).order(Arel.sql("COUNT(*) DESC")).limit(1).pick(:category_id)
    end
  end
end
