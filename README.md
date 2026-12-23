# singbox-config

An English-language skill for generating, migrating, and troubleshooting **sing-box 1.14.11 client configurations**. Covers TUN/VPN, system proxy, manual mixed/SOCKS/HTTP, SFM/SFA/SFI clients, DNS and traffic routing, remote rule-sets, Clash API selectors, and proxy node conversion.

## Release Target

**1.14.11 stable** is the pinned generation target. Release and tagged source checked December 23, 2026:

- [GitHub release](https://github.com/SagerNet/sing-box/releases/tag/v1.14.11)
- [Official configuration documentation](https://sing-box.sagernet.org/configuration/)
- [Migration guide](https://sing-box.sagernet.org/migration/)
- [Version-pinned source](https://github.com/SagerNet/sing-box/tree/v1.14.11)
- [Deprecated feature list](https://sing-box.sagernet.org/deprecated/)

[Changes since 1.14.10](https://github.com/SagerNet/sing-box/compare/v1.14.10...v1.14.11) affect FakeIP HTTPS/SVCB replies, reverse mapping, WebSocket Host fallback and process matching. The two client templates need no schema changes. The release also fixes DNS caching with TCP keepalive and an Android WireGuard/TUN routing loop. These fixes are not evidence of improved network reachability.

The 1.14.10 release removes the top-level CCM (Claude Code Multiplexer) and OCM (OpenAI Codex Multiplexer) services (`type: "ccm"` / `"ocm"`); the official removal note says to use ADE instead, and configurations declaring them now fail at decode. It also drops 32-bit desktop client builds (Windows x86 and Linux armv7l; 32-bit CLI builds remain). The `with_ccm` and `with_ocm` build tags are gone; custom Go 1.27+ builds need `http2legacy`, which the official binaries include.

Deprecated 1.14.0 fields (`download_detour`, implicit default HTTP client, inline `tls.acme`, DNS rule-action `strategy`, `rule_set_ip_cidr_accept_empty`, `independent_cache`, `store_rdrc` (also omit its timeout), and legacy DNS address-filter fields) remain omitted and are scheduled for removal in 1.16.0. The rolling 1.15.0 beta deprecations (TUN `stack`, numeric route-action `fallback_delay`, and legacy TLS fragmentation options) do not apply to 1.14.11.

The website includes newer development features. Check version badges and use the pinned release when validating compatibility.

## Configuration Variants

| Variant | Template | Use |
|---------|----------|-----|
| **1.14.11 TUN RealIP** | `references/templates/config-1.14.11-tun-realip.json` | Default; real DNS responses and domain recovery through reverse mapping/sniffing |
| **1.14.11 TUN FakeIP** | `references/templates/config-1.14.11-tun-fakeip.json` | Optional; more deterministic IP-to-domain recovery |

`references/template.json` is identical to the RealIP template. Custom system-proxy/manual modes are described in `references/network-modes.md`.

Both templates use typed DNS servers, optimistic/persistent DNS caching, explicit HTTP clients for rule-set downloads, and TUN `dns_mode: "hijack"`. IPv4-only defaults include an explicit empty AAAA response and an IPv4 TUN address. FakeIP additionally persists mappings with `store_fakeip`. The templates expose Clash API only on `127.0.0.1:9091`. An empty `secret` allows other local apps to control it. Recommend authentication on shared devices; never expose it to the LAN without protection.

The built-in policy targets **Russia: proxy listed blocked domains; connect directly otherwise**. It uses Runet Freedom's community `ru-blocked` domain list, ad blocking, and a `blocked-services` selector. Unmatched traffic and DNS remain direct/local; this is not a full-tunnel policy. Rule-sets download through the proxy with six-hour refreshes. RealIP uses proxied DoH for selected domains; optional FakeIP applies only to their address queries.

See [Russia DPI diagnostics](references/russia-dpi.md) for a stage-based recovery strategy: DNS/bootstrap, entry-IP reachability, SNI-dependent ClientHello failures, sustained transfers, UDP restrictions, and fail-closed fallback profiles. The [December evidence review](references/december-2026-evidence.md) preserves the SecurityLab/Red Atlas findings, independently recalculated dataset counts, and methodological limits locally; original article availability is not required. The November reports remain available as attributed local summaries:

- Distinguish IP drops from TLS/transport failures; a successful ping is not proof of TCP/UDP connectivity.
- Choose supported [VLESS alternatives to XHTTP](references/node-conversion.md#choosing-a-vless-alternative-to-xhttp): gRPC+TLS for an HTTP/2 trial, or matching HTTP/H2, WS, and HTTPUpgrade profiles. All require server support; no drop-in XHTTP conversion exists.
- Explain entry/exit separation, fail-closed client chains, and why split routing or blocking IP-check sites cannot guarantee entry secrecy.
- Document local SOCKS/HTTP authentication limits and avoid unverified SNI, fingerprint, mux, or fragmentation presets.
- Distinguish SNI-dependent responses from completed TLS and working VPN service; changing to gRPC/WS alone does not conceal the outer SNI.
- Use server-compatible SNI/ECH options only: ordinary TLS verification remains enabled, ECH needs matching server configuration, and Reality+ECH is rejected.
- Treat provider percentages and historical SNI results as dated measurements, not guaranteed working hostnames, national block rates, or automatic presets.

The release target is updated to the checked stable patch; selective routing and template node parameters are unchanged. No live ISP bypass or proxy-server reachability is claimed. Published-data verification is not a repetition of the author's network experiment.

Templates contain **placeholder node parameters**. Replace these and update selector/URLTest references before using a configuration.

## Files

- `SKILL.md`: entrypoint, scope, defaults, and mandatory configuration rules.
- `references/workflow.md`: generation questions and summary format.
- `references/config-schema.md`: 1.14.11 field reference.
- `references/cookbook.md`: DNS/routing mechanisms and configuration patterns.
- `references/december-2026-evidence.md`: self-contained December measurement audit, provenance, denominators, and limitations.
- `references/dns-routing.md`, `network-modes.md`, `rule-sets.md`, `node-conversion.md`: task-specific references.
- `references/templates/`: versioned RealIP and FakeIP templates.
- `scripts/validate.ps1`: structural checks and optional release-binary validation.

## Validation

From the skill root:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/validate.ps1
powershell -ExecutionPolicy Bypass -File scripts/validate.ps1 -SingBoxPath C:\tools\sing-box.exe
```

The binary must report version 1.14.11. The validator substitutes syntactically valid test credentials in temporary copies, retains the configuration structure, and runs `sing-box check`; it does not start TUN or connect to a proxy. Temporary copies are removed afterward.

For a generated configuration containing real node parameters:

```bash
sing-box version
sing-box check -c config.json
```

These checks validate configuration construction, not live connectivity, rule-set downloads, or platform VPN permissions.

## Scope

Client configuration only. Server-side proxy hosting, inbound TLS/ACME/Reality setup, and transparent gateway deployment are outside this skill's scope.
