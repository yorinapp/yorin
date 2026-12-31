# Cloudflare: check, block or plain error

`check-cases.json` pins how an HTTP answer is classified, on every platform and in `shared/novel-runtime`:

- **challenge**: a check the user can pass in the in-app browser. A 403/503 with `cf-mitigated: challenge`, or a
  page with a check's marks (`just a moment`, `cf-chl`, `challenge-platform`, `turnstile`).
- **blocked**: Cloudflare's own refusal ("Sorry, you have been blocked", error 1020 and its siblings). The body has
  one of `sorry, you have been blocked`, `you are unable to access`, `cf-error-details`, `error code: 1020`,
  `access denied | ` (case-insensitive, first 16 KB), and it is never a block when the answer carries
  `cf-mitigated: challenge` or a check mark, or a 520–527 status (Cloudflare's own "site is down" pages carry `cf-error-details` too). Its "Attention Required!" title alone does not make it a check. No
  browser is opened; the app says "<site> refused the request" with Try again and Open in browser (the system
  browser). The novel runtime reports it as `{"error":{"kind":"blocked","message":"The site refused the request.","url":...}}`.
- **none**: any other error status: the plugin's or app's own HTTP error.

Each case is `{name, status, headers, body, expected}`, all for `url`. Only example hosts and documentation IPs.
