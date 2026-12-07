# Adds users.learning_track inside the example's transaction, for specs of the migrations that read or wrote it.
module LegacyLearningTrack
  def write_learning_track(user, value)
    ActiveRecord::Base.connection.exec_update(
      "UPDATE users SET learning_track = #{ActiveRecord::Base.connection.quote(value)} WHERE id = #{user.id}"
    )
  end

  def read_learning_track(user)
    ActiveRecord::Base.connection.select_value("SELECT learning_track FROM users WHERE id = #{user.id}")
  end
end

RSpec.configure do |config|
  config.include LegacyLearningTrack, :legacy_learning_track
  config.before(:each, :legacy_learning_track) do
    ActiveRecord::Base.connection.add_column(:users, :learning_track, :string)
    ActiveRecord::Base.connection.clear_cache!
  end
  config.after(:each, :legacy_learning_track) do
    User.reset_column_information
    ActiveRecord::Base.connection.clear_cache!
  end
end
