# frozen_string_literal: true

module User::Omniauthable
  extend ActiveSupport::Concern

  TEMP_EMAIL_PREFIX = 'change@me'
  TEMP_EMAIL_REGEX  = /\A#{TEMP_EMAIL_PREFIX}/
  GHOSTNODE_RESERVED_USERNAME = /\Aclub(?:_|\z)/i # GhostNode (R7): club service accounts, see ghostnode_username

  included do
    devise :omniauthable

    def omniauth_providers
      Devise.omniauth_configs.keys
    end

    def email_present?
      email && email !~ TEMP_EMAIL_REGEX
    end
  end

  class_methods do
    def find_for_omniauth(auth, signed_in_resource = nil)
      # EOLE-SSO Patch
      auth.uid = (auth.uid[0][:uid] || auth.uid[0][:user]) if auth.uid.is_a? Hashie::Array
      identity = Identity.find_for_omniauth(auth)

      # If a signed_in_resource is provided it always overrides the existing user
      # to prevent the identity being locked with accidentally created accounts.
      # Note that this may leave zombie accounts (with no associated identity) which
      # can be cleaned up at a later date.
      user   = signed_in_resource || identity.user
      user ||= reattach_for_auth(auth)
      user ||= create_for_auth(auth)

      if identity.user.nil?
        identity.user = user
        identity.save!
      end

      user
    end

    private

    def reattach_for_auth(auth)
      # If allowed, check if a user exists with the provided email address,
      # and return it if they does not have an associated identity with the
      # current authentication provider.

      # This can be used to provide a choice of alternative auth providers
      # or provide smooth gradual transition between multiple auth providers,
      # but this is discouraged because any insecure provider will put *all*
      # local users at risk, regardless of which provider they registered with.

      return unless ENV['ALLOW_UNSAFE_AUTH_PROVIDER_REATTACH'] == 'true'

      email, email_is_verified = email_from_auth(auth)
      return unless email_is_verified

      user = User.find_by(email: email)
      return if user.nil? || Identity.exists?(provider: auth.provider, user_id: user.id)

      user
    end

    def create_for_auth(auth)
      # Create a user for the given auth params. If no email was provided,
      # we assign a temporary email and ask the user to verify it on
      # the next step via Auth::SetupController.show

      email, email_is_verified = email_from_auth(auth)

      user = User.new(user_params_from_auth(email, auth))

      begin
        user.account.avatar_remote_url = auth.info.image if /\A#{URI::DEFAULT_PARSER.make_regexp(%w(http https))}\z/.match?(auth.info.image)
      rescue Mastodon::UnexpectedResponseError
        user.account.avatar_remote_url = nil
      end

      user.mark_email_as_confirmed! if email_is_verified
      user.save!
      user
    end

    def email_from_auth(auth)
      strategy          = Devise.omniauth_configs[auth.provider.to_sym].strategy
      assume_verified   = strategy&.security&.assume_email_is_verified
      email_is_verified = auth.info.verified || auth.info.verified_email || auth.info.email_verified || assume_verified
      email             = auth.info.verified_email || auth.info.email

      [email, email_is_verified]
    end

    def user_params_from_auth(email, auth)
      {
        email: email || "#{TEMP_EMAIL_PREFIX}-#{auth.uid}-#{auth.provider}.com",
        agreement: true,
        external: true,
        account_attributes: {
          username: ensure_unique_username(ghostnode_username(auth)),
          display_name: display_name_from_auth(auth),
        },
      }
    end

    # GhostNode: prefer the GhostNode user name; fall back to the subject id when the name is
    # empty after cleaning or blocked by the admin's username rules. "club" and "club_*" are reserved
    # for the club service accounts of stage R7 (Ghostnode::Clubs) - no person can squat or imitate them.
    def ghostnode_username(auth)
      candidate = ensure_valid_username(GhostnodeSso.username_source(auth))
      return ensure_valid_username(auth.uid.to_s) if candidate.blank? || GHOSTNODE_RESERVED_USERNAME.match?(candidate) || UsernameBlock.matches?(candidate, allow_with_approval: false)

      candidate
    end

    def ensure_unique_username(starting_username)
      username = starting_username
      i        = 0

      # GhostNode fork (R2): case-insensitive like UniqueUsernameValidator, and the suffix never pushes the
      # name over Account::USERNAME_LENGTH_LIMIT (a 30-character GhostID name plus "_1" made the sign-in fail)
      while Account.with_username(username).with_domain(nil).exists?
        i       += 1
        suffix   = "_#{i}"
        username = "#{starting_username.first(Account::USERNAME_LENGTH_LIMIT - suffix.length)}#{suffix}"
      end

      username
    end

    def ensure_valid_username(starting_username)
      starting_username = starting_username.split('@')[0]
      temp_username = starting_username.gsub(/[^a-z0-9_]+/i, '')
      temp_username.truncate(30, omission: '')
    end

    def display_name_from_auth(auth)
      display_name = auth.info.full_name || auth.info.name || [auth.info.first_name, auth.info.last_name].join(' ')
      display_name.truncate(Account::DISPLAY_NAME_LENGTH_LIMIT, omission: '')
    end
  end
end
