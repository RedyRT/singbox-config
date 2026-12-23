---
name: singbox-config
description: "Use when generating, modifying, migrating, or troubleshooting sing-box 1.14.11 client configurations, including SFM/SFA/SFI/CLI, TUN/VPN, system proxy, RealIP/FakeIP, DNS hijacking, split routing, remote rule-sets, Clash API selectors, per-app routing, TLS/ECH, proxy chains, or Clash/V2Ray node conversion. Covers client devices connecting to proxy servers, not server-side proxy hosting."
---

# sing-box 1.14.11 Client Configuration Generator

Generate sing-box **1.14.11** client configurations for Russia with selective routing: listed blocked domains use the proxy, and unmatched traffic connects directly. This is not a full-tunnel policy. Use local DNS for unmatched domains and proxied DoH for selected domains.

**Scope:** TUN/VPN, system proxy, manual mixed/socks/http, SFM/SFA/SFI GUI clients, and command-line `sing-box run`. Server-side proxy listeners, TLS/ACME/Reality hosting, and transparent gateway deployments are outside this skill's scope.

## Release and Source Policy

- Target **1.14.11 stable** (release checked 2026-12-23). The December DPI evidence is historical, not a network test of this release.
- [Release](https://github.com/SagerNet/sing-box/releases/tag/v1.14.11), [official documentation](https://sing-box.sagernet.org/configuration/), [migration guide](https://sing-box.sagernet.org/migration/).
- The website is rolling documentation. Check each feature's version badge; do not generate features introduced after 1.14.11. Resolve ambiguities against the [v1.14.11 source](https://github.com/SagerNet/sing-box/tree/v1.14.11) and the matching binary.
- Keep `stack: "mixed"` and the stable boolean fragmentation options. Do not apply 1.15 beta migrations. Write `fallback_delay` as a duration string: `"300ms"`, not `300` (300 ns in route-options).
- In 1.14.11 exact `process_name` and `process_path` matches ignore case on Windows and macOS, but are case-sensitive on Linux. Do not extend this to regexes or Android package names.
- Generate only this target version; there is no version-selection wizard. Migrate older input configurations to this target.

## Reference Guide

Read only the references needed for the task:

| Task | Read |
|------|------|
| Generation flow, options, defaults, summary | `references/workflow.md` |
| TUN, system proxy, manual proxies, platform behavior | `references/network-modes.md` |
| DNS hijack, RealIP/FakeIP, caching, IPv6 | `references/dns-routing.md` |
| Clash/V2Ray conversion, VLESS alternatives to XHTTP, flow/TLS compatibility | `references/node-conversion.md` |
| Rule-set URLs and custom split routing | `references/rule-sets.md` |
| Supported fields and compatibility | `references/config-schema.md` |
| Connection lifecycle and troubleshooting | `references/cookbook.md` |
| Russia DPI/IP/SNI blocking, controlled tests, fallback strategy, entry/exit separation | `references/russia-dpi.md` |
| December 6–8 measurements, recalculated counts, methodology and evidence limits | `references/december-2026-evidence.md` |
| 1.14.11 TUN RealIP (default) | `references/templates/config-1.14.11-tun-realip.json` |
| 1.14.11 TUN FakeIP | `references/templates/config-1.14.11-tun-fakeip.json` |

`references/template.json` must be identical to the versioned RealIP template.

## Generation Flow

Read `references/workflow.md` when generating a new configuration.

- For full generation, ask only for missing options and node details. For conversion, validation or diagnosis alone, do not start a generation wizard.
- Full generation with nodes but no option: use **1.14.11 TUN RealIP** with built-in rules.
- Nodes and an option provided: do not ask again.
- Explicit routing requirements: apply them; ask only about unresolved choices.
- Existing configuration: ask only for information missing for the requested change.
- Unrecognized node format: ask only about the format or missing protocol fields.
- Unsupported transport: sing-box 1.14.11 cannot natively represent Xray XHTTP/splitHTTP. Request a supported server profile; never rename it to HTTP, discard required transport fields, or present a lossy conversion as runnable. For a VLESS HTTP/2 alternative, first consider an operator-provided gRPC+TLS profile; this is not wire-compatible with XHTTP or a proven DPI equivalent. See the transport decision table in `references/node-conversion.md`.

Prefer structured controls for policy choices. Treat subscriptions and node credentials as sensitive; do not echo them in summaries, logs or diagnostic examples.

Present a summary before generation. When the user has explicitly requested generation, generate immediately after the summary without another confirmation.

## Defaults and Variants

| Option | Use |
|--------|-----|
| **1.14.11 TUN RealIP** | Default; real DNS responses, `reverse_mapping: true`, sniffing, compatibility first |
| **1.14.11 TUN FakeIP** | Explicit need for deterministic connection IP-to-domain recovery; requires persistent FakeIP mappings |
| **Custom (1.14.11)** | TUN/VPN, system proxy, or manual mixed/socks/http with user-selected rules |

- IPv4-only: `dns.strategy: "ipv4_only"`, an explicit empty `NOERROR` response for AAAA queries, and only an IPv4 TUN address in TUN mode.
- Enable service selectors, `dns.optimistic` and `cache_file.store_dns`. The templates expose Clash API only on `127.0.0.1:9091`. An empty `secret` allows other local apps to control it. Recommend authentication on shared devices; never expose it to the LAN without protection.
- Enable `store_fakeip` only in the FakeIP variant.
- No platform package-name exclusions by default.
- Return JSON directly; write files only when requested.
- Replace the template's node placeholders and update every selector/URLTest reference to the actual node tags. Never present placeholder credentials as a runnable final configuration.

Prefer caching for latency. RealIP reverse mapping uses real A/AAAA answers, not HTTPS address hints, and cannot prevent poisoning. In Rule mode after earlier exceptions, selective FakeIP returns a synthetic A for listed names, suppresses AAAA and sends HTTPS/SVCB to proxied real DNS. The transport’s empty HTTPS/SVCB response applies only if explicitly routed there.

## Mandatory Configuration Rules

### TUN DNS Handling and Routing Order

Use `dns_mode: "hijack"` with `auto_route: true`. Leave `dns_address` unset to use the address following the TUN address. Explicit DNS addresses require matching `hijack-dns` rules.

Keep the first two route rules:

```json
[
  { "action": "sniff" },
  {
    "type": "logical",
    "mode": "or",
    "rules": [{ "protocol": "dns" }, { "port": 53 }],
    "action": "hijack-dns"
  }
]
```

This handles intercepted plain DNS before private-IP direct routing. Do not rely on `protocol: "dns"` alone. Retain `route.auto_detect_interface: true` for outbound interface selection where supported; check platform overrides and exclusions.

After private-IP direct routing, apply Clash modes, ad rejection, and blocked-domain routing. Do not globally reject STUN, DoT, or UDP 443/QUIC. Application-managed encrypted DNS may bypass domain policy; diagnose it per application.

### DNS and Migration

- Use typed DNS servers with a tag and type-specific fields (`server` for network resolvers, not for `local`, `hosts` or `fakeip`). Legacy DNS server formats and the top-level `dns.fakeip` block are removed.
- Use the `hijack-dns` route action instead of the removed DNS outbound.
- Use `domain_resolver` / `route.default_domain_resolver` instead of DNS rules matching `outbound: "any"`. A directly dialed DNS transport with a hostname needs its own independent `domain_resolver`.
- Omit deprecated 1.14.0 fields scheduled for removal in 1.16.0: `independent_cache`, `store_rdrc` (also omit its timeout), remote rule-set `download_detour`, implicit default HTTP client, inline `tls.acme`, DNS rule-action `strategy`, `rule_set_ip_cidr_accept_empty`, and legacy DNS address filters without `match_response`.
- For hosts fallback, use `preferred_by: "hosts"`.
- For response filtering, use a top-level `evaluate` rule followed by `match_response` and `respond` or another final action. Do not combine `query_type`/`ip_version` with legacy DNS address filters or DNS rule-action `strategy`; this can reject the configuration at startup.
- Global `dns.strategy` and resolver/route-resolve strategies remain supported. Use explicit DNS rules for filtering application AAAA queries; see `references/dns-routing.md`.
- Prefer `action: "reject"` for ordinary blocking; `type: "block"` is only needed for a selectable blocking outbound.
- Do not generate or migrate top-level `services` with `type: "ccm"` or `type: "ocm"`: both were removed in 1.14.10 and fail at decode. The official removal note says to use ADE instead.
- 1.14.11 rejects unknown fields in `route-options`, DNS `route-options`, and `reject` rule actions; include only documented fields in those action objects.

### HTTP Clients

Define top-level `http_clients` and a string tag in `route.default_http_client`, or an explicit per-rule-set `http_client` (tag or inline object). The templates download through `rule-set-proxy` with `detour: "proxy"`. Proxy bootstrap uses `local-dns`, independent of remote DNS and downloaded lists. If bootstrap is blocked, use a verified reachable resolver or supplied server IP; do not introduce a proxy-resolution loop. A cached list or `initial_path` can seed startup.

### IPv6

Only enable dual-stack TUN when the user confirms working network IPv6 and requests it. Then add an IPv6 TUN address, remove the AAAA-suppression rule, adjust DNS/resolver strategies, and add a FakeIP IPv6 range if using FakeIP. HTTPDNS and application-managed DoH can bypass sing-box DNS rules; IPv4-only DNS is not a universal IPv6 leak-prevention mechanism.

## Routing Decisions

- Start from routing intent, not DNS selection.
- A domain that must use the proxy needs an explicit route rule before the direct fallback and a matching remote DNS rule. For a required fail-closed policy, remove Direct-mode bypasses in both DNS and routing and exclude direct selector paths.
- A domain that must connect directly needs both DNS and route rules before the relevant fallbacks.
- Use the community `geosite-ru-blocked` domain list; do not infer blocking from country, language, TLD, or hosting ASN. Add service lists only when requested or needed for an observed omission.
- GUI / Clash API selector state is a runtime fact; JSON `default` is not necessarily the current selection. `dns.final` does not follow selector state.

The `blocked-services` selector defaults to `proxy`; selecting `direct` deliberately overrides traffic routing but does not switch its DNS policy. `proxy` itself has no direct member. VLESS/Reality in the template is a credential placeholder, not a universal Russia recommendation: preserve supplied protocol, SNI, and server parameters. Read `references/russia-dpi.md` before recommending fragmentation, spoofing, or transport changes.

For troubleshooting, identify the application/version, embedded core/version, and effective configuration before attributing failures to censorship. Distinguish endpoint blocking from allowlist-only access. A browser-like uTLS fingerprint is not proof of browser-equivalent behavior or censorship resistance; preserve supported supplied values rather than applying a purported universal fingerprint fix.

For blocking reports, distinguish DNS failure, dropped endpoint IP, SNI-dependent ClientHello failure, and post-handshake stalls before tuning the client. Ping/TCP success is not proof of TLS or authenticated proxy service. Read `references/december-2026-evidence.md` for the December data and `references/russia-dpi.md` for the stage-based strategy. gRPC/WS still have an outer TLS handshake; changing transport alone is not a remedy for a filtered IP/SNI pair. Do not copy historical “working” SNI names, disable certificate verification, or assume ECH works with Reality.

Selective routing does not guarantee concealment of the entry IP. Keep the default selective policy unless the user requests a change; use complete, tested proxy profiles for protected fallbacks, not a silent fallback to direct.

## Validation

From the skill root, validate templates and (when available) temporary instantiated copies with the matching binary:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/validate.ps1
powershell -ExecutionPolicy Bypass -File scripts/validate.ps1 -SingBoxPath C:\tools\sing-box.exe
```

For a generated configuration with real node parameters:

```bash
sing-box version
sing-box check -c config.json
```

Require version 1.14.11 for the release-specific check. A configuration check does not prove proxy reachability, remote rule-set availability, or platform VPN permissions.
