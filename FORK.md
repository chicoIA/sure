# Fork changes (branch `familia`)

Based on Sure `v2026.12.9` (AGPL-3.0). Changed on 2026-12-23. One rule: **the app sends nothing anywhere unless a user chose it.**

Removed:

- PostHog, daily usage counting and the chart feedback form.
- Sentry, Skylight, Logtail and Langfuse: gems or initializers are gone, so setting their keys does nothing.
  The `sentry-*` gems stay, never initialized, because upstream calls `Sentry.capture_*` in many files.
- The account logo search (Google, Yandex, DuckDuckGo, app stores). Upload a file instead.
- GitHub release notes: the "What's new" page and popup.
- The automatic switch to Yahoo Finance or Frankfurter when the chosen provider has no key. Choose them in Settings to use them.
- Any other host in the Content-Security-Policy. This also turns off Plaid Link and Brandfetch logos.

The public demo monitoring API key is refused.

Know before you use it:

- **Build the image yourself.** `compose.example.yml`, `compose.example.ai.yml` and the Helm chart still point to the upstream image, which has
  the telemetry. Pass `--build-arg SURE_VERSION=2026.12.9`
  (backups need it) and tag it `local/sure-familia:2026.12.9`: that is the name `sure-backup recover` looks for.
- Keep uploads on local disk or `generic_s3`. The browser policy blocks images served straight from Amazon S3, Cloudflare R2 or Google.
- Remote logos that a bank, price provider or import brings show as broken images.
- The mobile app in `mobile/` is unchanged and starts pointed at `demo.sure.am`. Use the web app.

When merging a new upstream tag, search again for outbound calls and run the tests;
`test/integration/content_security_policy_test.rb` fails if the browser policy allows another host.
