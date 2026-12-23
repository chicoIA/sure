require "test_helper"

class ContentSecurityPolicyTest < ActionDispatch::IntegrationTest
  test "sends a nonce-based CSP header that forbids unsafe-inline scripts" do
    get new_session_url

    csp = response.headers["Content-Security-Policy"]
    assert csp.present?, "Content-Security-Policy header must be set"

    script_src = csp[/script-src ([^;]+)/, 1]
    assert_includes script_src, "'self'"
    assert_match(/'nonce-[0-9a-f]+'/, script_src)
    assert_not_includes script_src, "'unsafe-inline'", "script-src must never allow unsafe-inline"
    assert_not_includes script_src, "'unsafe-eval'", "script-src must never allow unsafe-eval"

    assert_includes csp, "object-src 'none'"
    assert_includes csp, "base-uri 'self'"
    assert_includes csp, "frame-ancestors 'self'"
  end

  test "a first visit straight to sign-up or password reset gets a nonce" do
    [ new_registration_url, new_password_reset_url ].each do |url|
      reset!
      get url

      nonce = csp_directive("script-src").join(" ")[/'nonce-([0-9a-f]+)'/, 1]
      assert nonce, "no nonce on #{url}"
      assert_select "script:not([src])[nonce=?]", nonce, minimum: 1
    end
  end

  test "the browser may not load anything from another host" do
    sign_in users(:family_admin)
    get root_path

    assert_no_match(%r{https:|http:|//}, response.headers["Content-Security-Policy"])
    assert_equal "same-origin", response.headers["Referrer-Policy"]
    assert_select "script[src^=http], link[rel=stylesheet][href^=http], iframe[src^=http], img[src^=http]", count: 0
  end

  test "no template loads an image, script, style or frame from another host" do
    external = /image_tag\(?\s*["']https?:|<(?:img|script|iframe|link)\b[^>]*(?:src|href)=["']https?:/
    offenders = Rails.root.glob("app/**/*.erb").select { |file| file.read.match?(external) }

    assert_empty offenders.map { |file| file.relative_path_from(Rails.root).to_s }
  end

  test "the CSP nonce sent in the header matches the nonce rendered on inline scripts" do
    get new_session_url

    csp = response.headers["Content-Security-Policy"]
    nonce = csp[/'nonce-([0-9a-f]+)'/, 1]
    assert nonce.present?

    inline_scripts = assert_select "script:not([src])"
    assert_select "script:not([src])[nonce=?]", nonce, count: inline_scripts.size
  end

  test "the cached account sidebar still runs its script in a new session" do
    store = ActiveSupport::Cache::MemoryStore.new
    original = [ ActionController::Base.perform_caching, ActionController::Base.cache_store ]
    ActionController::Base.perform_caching = true
    ActionController::Base.cache_store = store

    nonces = 2.times.map do
      reset!
      sign_in users(:family_admin)
      get root_path

      nonce = response.headers["Content-Security-Policy"][/'nonce-([0-9a-f]+)'/, 1]
      sidebar_script = css_select("script").find { |script| script.text.include?("__sidebarExpandAllBound") }
      assert sidebar_script, "the account sidebar script is rendered"
      assert_equal nonce, sidebar_script["nonce"]
      nonce
    end

    assert_not_equal nonces.first, nonces.last, "each session gets its own nonce"
  ensure
    ActionController::Base.perform_caching, ActionController::Base.cache_store = original
  end

  test "sends the permissions policy as Permissions-Policy as well as Feature-Policy" do
    get new_session_url

    assert_includes response.headers["Feature-Policy"], "camera 'none'"
    permissions = response.headers["Permissions-Policy"].split(", ")
    %w[camera microphone geolocation usb payment fullscreen].each do |feature|
      assert_includes permissions, "#{feature}=()"
    end
  end

  test "allows a plain-http generic S3 endpoint for images" do
    with_env_overrides(GENERIC_S3_ENDPOINT: "http://minio.local:9000", GENERIC_S3_BUCKET: "sure", GENERIC_S3_FORCE_PATH_STYLE: "true") do
      get new_session_url
      assert_includes csp_directive("img-src"), "http://minio.local:9000"
      assert_not_includes csp_directive("img-src"), "http://sure.minio.local:9000"
    end

    with_env_overrides(GENERIC_S3_ENDPOINT: "http://minio.local:9000/", GENERIC_S3_BUCKET: "sure", GENERIC_S3_FORCE_PATH_STYLE: "false") do
      get new_session_url
      assert_includes csp_directive("img-src"), "http://minio.local:9000"
      assert_includes csp_directive("img-src"), "http://sure.minio.local:9000"
    end
  end

  test "adds no S3 image origin without a usable endpoint" do
    [ nil, "", "minio.local" ].each do |endpoint|
      with_env_overrides(GENERIC_S3_ENDPOINT: endpoint) do
        get new_session_url
        assert_equal %w['self' data: blob:], csp_directive("img-src")
      end
    end
  end

  private
    def csp_directive(name)
      response.headers["Content-Security-Policy"][/#{name} ([^;]+)/, 1].to_s.split
    end
end
