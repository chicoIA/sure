# Be sure to restart your server when you modify this file.
#
# See the Securing Rails Applications Guide for more information:
# https://guides.rubyonrails.org/security.html#content-security-policy-header
#
# Deliberately excluded directives:
# - form-action: the OAuth authorization consent form
#   (app/views/doorkeeper/authorizations/new.html.erb) and the redirect pages
#   in app/views/doorkeeper/authorizations/form_post.html.erb /
#   app/views/sessions/mobile_sso_start.html.erb submit to a caller-registered
#   redirect_uri or custom URL scheme (e.g. "sureapp://") that isn't known
#   ahead of time, so a static allowlist can't cover it without breaking
#   every third-party OAuth client and the mobile app's SSO flow.
# - report-uri: no violation-collection endpoint exists yet; add one before
#   relying on this for detection rather than just enforcement.
# A CSP source with a path matches only that path, so external URLs are
# reduced to their origin (scheme, host and a non-default port).
csp_origin = lambda do |url|
  uri = URI.parse(url.to_s.strip)
  next unless %w[http https].include?(uri.scheme) && uri.host.present?

  port = uri.port == uri.default_port ? "" : ":#{uri.port}"
  "#{uri.scheme}://#{uri.host}#{port}"
rescue URI::InvalidURIError
  nil
end

Rails.application.configure do
  config.content_security_policy do |policy|
    policy.default_src :self
    policy.font_src    :self, :data
    # blob: is required for the profile-picture upload preview
    # (app/javascript/controllers/profile_image_preview_controller.js uses
    # URL.createObjectURL(file) to show the selected file before it's saved).
    #
    # The origin of a generic_s3 endpoint is allowed explicitly. Without
    # path-style URLs the bucket is a subdomain of the endpoint host.
    s3_image_origins = lambda do
      s3_origin = csp_origin.call(ENV["GENERIC_S3_ENDPOINT"])
      next [] unless s3_origin

      bucket = ENV["GENERIC_S3_BUCKET"].to_s.strip
      path_style = ActiveModel::Type::Boolean.new.cast(ENV.fetch("GENERIC_S3_FORCE_PATH_STYLE", "false"))
      origins = [ s3_origin ]
      origins << s3_origin.sub("://", "://#{bucket}.") if bucket.match?(/\A[a-z0-9.-]+\z/i) && !path_style
      origins
    end
    policy.img_src :self, :data, :blob, s3_image_origins

    # This fork loads nothing from other hosts: no analytics, no bank widget
    # (Plaid Link), no remote logos. The browser enforces it, so an upstream
    # merge that brings a third party back fails closed.
    policy.frame_src   :self
    policy.script_src  :self
    policy.connect_src :self
    # unsafe-inline is scoped to styles only, never scripts. Category/tag
    # colors are the only user-influenced values rendered into style="..."
    # attributes, and Category#color / Tag#color are validated server-side
    # against /\A#[0-9A-Fa-f]{6}\z/ (see app/models/category.rb,
    # app/models/tag.rb), so this can't be used to inject arbitrary CSS —
    # nonces don't cover inline style *attributes* (only <style> elements),
    # and this app relies on inline styles too heavily (D3 charts, dynamic
    # widget sizing) to refactor them all away in this change.
    policy.style_src :self, :unsafe_inline
    policy.object_src :none
    # Blocks a classic CSP bypass: an attacker-injected <base href="...">
    # tag would otherwise silently redirect every relative script/asset URL
    # (including importmap-resolved module specifiers) to an attacker origin.
    policy.base_uri :self
    # CSP's modern replacement for X-Frame-Options; kept even though Rails
    # already sends X-Frame-Options: SAMEORIGIN by default, since
    # frame-ancestors is what's actually enforced by current browsers and
    # supports non-SAMEORIGIN cases X-Frame-Options can't express.
    policy.frame_ancestors :self
  end

  # Every <script> element must carry this nonce to execute — an attacker
  # who injects a script tag via an XSS payload has no way to predict or
  # read it (Rails ties it to the session id; browsers also hide nonce
  # attributes from generic DOM access), so injected markup without the
  # nonce is simply not executed. Deliberately NOT applied to style-src:
  # nonces only cover <style> elements, not inline style="..." attributes,
  # so it would give no benefit there and just make it look like inline
  # styles need per-element upkeep they don't.
  # A first visit (an invitation or password reset link) has no session id yet;
  # an empty nonce would make the browser block every script on that page.
  config.content_security_policy_nonce_generator = ->(request) { request.session.id&.to_s.presence || SecureRandom.hex(16) }
  config.content_security_policy_nonce_directives = %w[script-src]

  # CSP_REPORT_ONLY=true sends the same policy as
  # Content-Security-Policy-Report-Only: the browser reports violations in
  # its console but blocks nothing. An escape hatch for self-hosted setups
  # that inject their own scripts (see docs/hosting/content-security-policy.md).
  config.content_security_policy_report_only = ActiveModel::Type::Boolean.new.cast(ENV.fetch("CSP_REPORT_ONLY", "false"))
end
