# The account's icon: an uploaded or fetched logo, the Brandfetch logo for the
# institution domain, or the provider's logo, in that order unless the user
# chose Brandfetch over the stored logo.
module Account::Logoable
  extend ActiveSupport::Concern

  LOGO_CONTENT_TYPES = %w[image/png image/jpeg image/gif image/webp image/vnd.microsoft.icon image/x-icon].freeze
  LOGO_MAX_SIZE = 1.megabyte

  included do
    has_one_attached :logo, dependent: :purge_later
    # "brandfetch" shows the Brandfetch logo over a stored one, which is kept
    # to switch back to.
    enum :logo_selection, { automatic: "automatic", brandfetch: "brandfetch" }, default: :automatic, prefix: :logo
    # Only new uploads: logos stored before this check must not block saves.
    validate :logo_is_small_raster_image, if: -> { attachment_changes.key?("logo") && logo.attached? }
    # The account sidebar is cached by the accounts' updated_at, which an
    # attachment alone does not change.
    before_save { self.updated_at = Time.current if attachment_changes.key?("logo") }
  end

  def logo_url
    if logo_brandfetch? && brandfetch_logo_url
      brandfetch_logo_url
    else
      stored_logo_url || fallback_logo_url
    end
  end

  # Names what #logo_url shows with a value that stays the same from one
  # render to the next. A stored logo's URL carries an expiry when
  # config.active_storage.urls_expire_in is set (as in production); that
  # expiry is rounded to the end of the day, so the URL stays the same through
  # the day and changes at the daily rollover, while its blob doesn't. The same image uploaded
  # again is a new blob, and the old one is purged, so the blob's id names it
  # rather than its checksum.
  #
  # Where stored URLs expire, the day is part of it too: a logo kept across
  # visits keeps the URL it was rendered with, so one that hasn't loaded yet
  # (in a closed group) must not be kept past its URL's expiry.
  def logo_identity
    if logo_brandfetch? && brandfetch_logo_url
      brandfetch_logo_url
    elsif logo.attached? && logo.blob.persisted?
      [ "blob:#{logo.blob.id}", (Time.current.to_date if ActiveStorage.urls_expire_in) ].compact.join(":")
    else
      fallback_logo_url
    end
  end

  # What shows without a stored logo, and so what removing it brings back.
  def fallback_logo_url
    brandfetch_logo_url || provider&.logo_url.presence
  end

  # A rejected upload re-rendered in the form is attached but unsaved and has no URL yet.
  #
  # With config.active_storage.urls_expire_in set, a blob URL carries its
  # expiry, to the millisecond by default, so each render made a new URL and
  # the browser fetched the logo again on every page, showing the initials
  # until it arrived. The expiry is rounded to the end of that day instead:
  # the URL stays the same all day, so the browser's cache serves it, and it
  # still expires no sooner than configured (at most a day later). It changes
  # on the same day boundary as #logo_identity.
  def stored_logo_url
    return unless logo.attached? && logo.blob.persisted?

    expiry = ActiveStorage.urls_expire_in && { expires_in: nil, expires_at: (Time.current + ActiveStorage.urls_expire_in).end_of_day }
    Rails.application.routes.url_helpers.rails_blob_path(logo, only_path: true, **expiry.to_h)
  end

  def brandfetch_logo_url
    return if institution_domain.blank? || Setting.brand_fetch_client_id.blank?

    logo_size = Setting.brand_fetch_logo_size
    "https://cdn.brandfetch.io/#{institution_domain}/icon/fallback/lettermark/w/#{logo_size}/h/#{logo_size}?c=#{Setting.brand_fetch_client_id}"
  end

  # Where the stored logo came from: a favicon service, "appstore",
  # "googleplay" or "rustore", or nil for an upload.
  def logo_source
    logo.blob.metadata["logo_source"] if logo.attached?
  end

  # Applies the choice made in the account form: "brandfetch" or "stored" to switch what is shown without deleting the
  # stored logo, or "remove", which goes back to the fallback icon. Returns false when the choice could not apply.
  def choose_logo(choice)
    case choice
    when "brandfetch" then brandfetch_logo_url.present? && update!(logo_selection: :brandfetch)
    when "stored" then logo.attached? && update!(logo_selection: :automatic)
    when "remove"
      logo.purge if logo.attached?
      update!(logo_selection: :automatic, updated_at: Time.current)
    else false
    end
  end

  private
    # SVG is excluded: it can carry scripts and is not served inline anyway.
    def logo_is_small_raster_image
      unless logo.content_type.in?(LOGO_CONTENT_TYPES)
        errors.add(:logo, :invalid_content_type)
      end

      if logo.blob.byte_size > LOGO_MAX_SIZE
        errors.add(:logo, :too_large, max_size: LOGO_MAX_SIZE / 1.megabyte)
      end
    end
end
