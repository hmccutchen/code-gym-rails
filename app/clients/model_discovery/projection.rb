module ModelDiscovery::Projection
  private

  def display_name(value, key: nil)
    return unless value.is_a?(String) && value.valid_encoding? && value.bytesize <= 256
    return if value.blank? || value.match?(/[\p{Cc}\p{Cf}<>]/) || (key && value.include?(key))

    value
  end

  def iso_date(value)
    return unless value.is_a?(String) && value.match?(/\A\d{4}-\d{2}-\d{2}\z/)

    Date.iso8601(value).iso8601
  rescue Date::Error
    nil
  end

  def positive_integer(value)
    value if value.is_a?(Integer) && value.between?(1, 100_000_000)
  end

  def string_list(value, key: nil)
    return unless value.is_a?(Array) && value.size <= 32
    return unless value.all? { |item| item.is_a?(String) && item.match?(/\A[A-Za-z][A-Za-z0-9_-]{0,63}\z/) }

    return if key && value.any? { |item| item.include?(key) }

    value.uniq
  end

  def boolean(value)
    value if value == true || value == false
  end
end
