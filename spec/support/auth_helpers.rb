module AuthHelpers
  # Accounts have chosen a track, as the dual-write release writes it, unless a first-run spec passes track_chosen: false.
  def create_user_with_key(email: "dev@example.com", time_zone: "UTC", track_chosen: true)
    user = User.create!(email: email, time_zone: time_zone, **chosen_track(track_chosen))
    user.update!(provider: "anthropic", api_keys: { "anthropic" => "sk-ant-test-key" })
    user
  end

  # Every system spec logs in as this fake-provider user; a new account receives one initial exercise.
  def create_fake_provider_user(email: nil, time_zone: "UTC", track_chosen: true,
                                daily_section_count: nil, code_review_support: nil)
    User.create!(
      email: email || "fake-user-#{SecureRandom.hex(4)}@example.com",
      time_zone: time_zone,
      **chosen_track(track_chosen),
      daily_section_count: daily_section_count,
      section_kind_support_modes: code_review_support ? { "code_review" => code_review_support } : {},
      provider: "fake", api_keys: { "fake" => "fake-test-key" }
    )
  end

  def chosen_track(chosen)
    { track_chosen_at: chosen ? Time.current : nil }
  end

  # The code is minted after the POST because #authenticate_login_code reads the current digest.
  def login_as(user)
    post login_path, params: { email: user.email }
    post verify_login_code_path, params: { code: user.generate_login_code! } unless user.reload.two_factor_enabled?
  end

  def visit_as(user)
    visit login_path
    fill_in "Email *", with: user.email
    click_button "Send code"
    return if user.reload.two_factor_enabled?

    fill_in "6-digit code from the email", with: user.generate_login_code!
    click_button "Verify code"
  end

  def enroll_second_factor(user)
    secret = User::Authenticator.new_secret
    previous_step_code_leaving_the_current_one_unused = current_totp(secret, at: User::Authenticator::TOTP_INTERVAL.seconds.ago)
    outcome = user.enable_second_factor!(previous_step_code_leaving_the_current_one_unused, secret: secret)
    [ secret, outcome.recovery_codes ]
  end

  def current_totp(secret, at: Time.current)
    ROTP::TOTP.new(secret).at(at)
  end

  # A hardcoded wrong code could match the random real one, so derive one that never collides.
  def wrong_code_for(raw_code)
    format("%06d", (raw_code.to_i + 1) % 1_000_000)
  end
end

RSpec.configure do |config|
  config.include AuthHelpers, type: :request
  config.include AuthHelpers, type: :helper
  config.include AuthHelpers, type: :system
  config.include AuthHelpers, type: :job
  config.include AuthHelpers, type: :model
end
