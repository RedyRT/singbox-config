# sing-box 1.14.11 Cookbook — How It Works and Configuration Patterns

> This document explains the **execution flow and interactions** of sing-box components; it is not a field reference (see config-schema.md for the field reference).

Target: [stable 1.14.11](https://github.com/SagerNet/sing-box/tree/v1.14.11). Consult the [official migration guide](https://sing-box.sagernet.org/migration/) and version badges when using the rolling documentation.

## 1. Connection Lifecycle: From TUN to the Destination

```
App initiates a connection (e.g. curl google.com)
  │
  ▼
① TUN captures IP packets → creates InboundContext (source IP/port, destination IP/port)
  │
  ▼
② matchRule() — main routing engine, iterates through route.rules in order
  │
   ├─ Looks up process information when needed and supported
   ├─ FakeIP reverse lookup: is the destination IP in the fakeip store?
   │    Yes → restores metadata.Destination from IP to domain name, sets FakeIP=true
   ├─ RealIP reverse mapping: does the real destination IP have a DNS mapping?
   │    Yes → metadata.Domain = mapped domain name, for domain rule matching
  │
   ├─ Iterates through rules (first-final-action-wins):
   │    Rule 0: action=sniff → peeks at data, identifies protocol/domain, [does not stop; continues to the next rule]
   │    Rule 1: action=hijack-dns → matches? → hands off to DNS processing [stops]
   │    Rule 2: action=route → matches? → selects outbound [stops]
  │    Rule N: ...
  │
  ▼
③ Executes final action:
   hijack-dns → enters DNS routing (see Section 2)
   route      → sends the connection to the selected outbound
   reject     → rejects or closes the connection (depends on protocol and stage)
```

### Key Concepts

**Non-final actions (sniff/resolve/route-options) do not stop rule iteration.** They modify metadata and then continue matching the next rule. This means:

```
Rule 0: { "action": "sniff" }              ← identifies the domain google.com
Rule 1: { "domain": "google.com", ... }    ← can now match the domain
```

Put sniff before rules that depend on the sniffed name or protocol. A domain can already be available from a proxy request, FakeIP or reverse mapping.

**Final actions (route/reject/hijack-dns) stop iteration immediately.** The first matching final action determines the fate of the connection; subsequent rules are not evaluated.

### When FakeIP Reverse Lookup Happens

FakeIP reverse lookup happens **before** rule iteration. Example with a selected domain:
- The app connects to 198.18.0.32:443
- matchRule first checks the fakeip store → finds 198.18.0.32 = google.com
- metadata.Destination becomes google.com
- Domain rules can match this name unless sniffing supplies a different name.

### When RealIP Reverse Mapping Happens

The RealIP template enables `dns.reverse_mapping`. Real A/AAAA answers create TTL-bound in-memory mappings, not entries for HTTPS hints. A hit can populate `metadata.Domain` before sniffing. A sniffed name can replace it; domain matchers prefer `metadata.Domain` over `Destination.Fqdn` rather than matching both.

The default 1.14.11 RealIP template combines `dns.reverse_mapping`, `dns.optimistic`, `store_dns`, and explicit HTTP clients for remote rule-set downloads.

RealIP gives applications real IPs and natural cache/debugging behavior. Shared IPs, expired mappings, ECH, and unsniffable traffic reduce domain attribution certainty. `reverse_mapping` does not prevent DNS poisoning; selected proxy domains need matching remote DNS rules. See `russia-dpi.md` for network filtering diagnostics.

## 2. DNS Query Flow

DNS queries have two entry points:

```
Entry A: hijack-dns (routing rule interception)
  App DNS query (UDP/TCP port 53) → routing rule match → hijack-dns → DNS routing

Entry B: domain_resolver (outbound domain resolution)
  Outbound needs to resolve a domain → directly calls the specified DNS server, [bypasses dns.rules]
```

### DNS Rule Matching

```
DNS query arrives
  │
  ▼
Iterates through dns.rules (matches in order; the first final action takes effect):
  │
   ├─ OR within each destination, port, source-address or source-port group; AND across groups and other conditions
   │   Example: domain_suffix=["cn","com.cn"] AND query_type=["A"]
   │   Meaning: (suffix is cn or com.cn) AND (query type is A)
  │
   ├─ Actions:
   │   route  → sends to the specified DNS server
    │   reject → returns REFUSED by default
  │
    ├─ evaluate → queries a server and saves a response; continues matching
    │   match_response + ip_accept_any/ip_cidr/ip_is_private/response_rcode
    │   → tests the evaluated response
    │   respond → returns that response; route → queries the selected server
  │
  ▼
No rule matches → uses the server specified by dns.final
```

### Hosts Fallback

Match domains actually provided by the hosts transport:

```json
{ "preferred_by": "hosts", "action": "route", "server": "hosts" }
```

### Explicit Response Matching

Optional `dns.rules` tail after hosts, mode overrides, ad blocking and protected domains. For remaining address queries only, try local DNS, return a response containing an address or fall back to remote DNS. Retain the template resolvers and `route.default_domain_resolver`.

```json
[
  { "query_type": ["A", "AAAA"], "action": "evaluate", "server": "local-dns" },
  { "query_type": ["A", "AAAA"], "match_response": true, "ip_accept_any": true, "action": "respond" },
  { "query_type": ["A", "AAAA"], "action": "route", "server": "remote-dns" }
]
```

This is not a poisoning detector: a poisoned address still satisfies `ip_accept_any`. Keep explicit remote DNS rules for known proxied domains. `evaluate` must be top-level; `match_response: true` refers to the latest untagged evaluation. Tagged evaluations use a string in `match_response`.

Do not mix legacy DNS address filters or DNS rule-action `strategy` with `query_type`/`ip_version` or response-matching features; such combinations can fail at startup.

### Cache Persistence and Isolation

1.14.11 keys DNS caches by transport automatically. Omit `independent_cache`. Replace deprecated `store_rdrc` with `experimental.cache_file.store_dns: true` and remove the old `rdrc_timeout`.

`dns.optimistic: true` serves an expired cached response while refreshing it in the background, within the default `3d` window. It accepts an object such as `{"enabled": true, "timeout": "1h"}` and conflicts with `disable_cache` / `disable_expire`. DNS rule actions can set `disable_optimistic_cache` for selected queries.

## 3. How DNS Strategy (strategy) Works

Global `dns.strategy` controls address lookup preferences; `ipv4_only` requests IPv4, `ipv6_only` requests IPv6, and `prefer_ipv4` / `prefer_ipv6` order dual-stack results. Resolver and route `resolve` strategies remain supported.

Do not assume this alone filters every application DNS packet. For the bundled IPv4-only policy, put this rule first:

```json
{ "query_type": "AAAA", "action": "predefined", "rcode": "NOERROR" }
```

It returns a successful empty response for intercepted AAAA queries before hosts, Clash modes, or FakeIP rules. Remove it when enabling full IPv6 support. HTTPDNS and application-managed DoH are outside this rule's scope.

## 4. Complete FakeIP Lifecycle

Assume `google.com` is explicitly selected, an A query reaches FakeIP, sniffing does not replace the name, and the selected proxy supports domain destinations.

```
① DNS query: google.com A?
   │
   ▼
② dns.rules matches the fakeip server
   │
   ▼
③ FakeIP generation:
   - Allocates IPs sequentially from inet4_range (198.18.0.0/15)
   - Stores a bidirectional mapping: 198.18.0.32 ↔ google.com
   - Persists to cache.db when store_fakeip=true
   │
   ▼
④ Returns 198.18.0.32 to the app
   │
   ▼
⑤ App connects to 198.18.0.32:443
   │
   ▼
⑥ TUN captures → matchRule():
   - Looks up the fakeip store: 198.18.0.32 → google.com
   - metadata.Destination = google.com (no longer an IP)
   - metadata.FakeIP = true
   │
   ▼
⑦ Routing rules can match the restored name google.com
   │
   ▼
⑧ Outbound establishes a connection using the domain google.com
   (the proxy protocol sends the domain; the remote server resolves the real IP)
```

### FakeIP Step 7: Outbound Type Determines DNS Resolution (Verified Against Source Code)

After FakeIP reverse lookup restores the domain and routing rules select an outbound, the actual DNS resolution behavior varies by outbound type:

| Outbound type | DNS behavior |
|---------|---------|
| **domain-capable proxy** | Usually forwards the destination name for remote resolution, unless already resolved locally. |
| **direct** | For a domain, use outbound `domain_resolver`, then `route.default_domain_resolver`. A sole DNS transport can be implicit; do not rely on an implicit choice with several. |

**Key implications:**
- In the bundled selective FakeIP variant, `dns.final: "local-dns"` handles all unmatched domains, including address queries. Selected non-address queries use `remote-dns`.
- `dns.final` handles unmatched DNS queries, not the choice of an explicit outbound resolver.
- Proxy server bootstrap and DNS-loaded ECH can require local queries even when the proxy resolves the destination.

### FakeIP Cache Pitfalls

`store_fakeip: true` persists mappings. An app may retain a synthetic IP after DNS rules change. A retained mapping restores the name; **current** routing rules then apply. Deleting the mapping first can cause `missing fakeip record`. Refresh application and OS DNS caches and reconnect before considering any reset. Use separate cache files, not just `cache_id`, to isolate profiles’ FakeIP records.

### Choosing Between RealIP and FakeIP Templates

| Template | Advantages | Trade-offs |
|------|------|------|
| RealIP template (compatibility first) | Applications receive real IPs; browser Local Network Access, Service Workers, system caches, and packet-capture debugging behave more intuitively; suitable for most TUN and browser scenarios. | Domain recovery relies on TTL-based `dns.reverse_mapping` mappings and sniffing, and may be less certain than FakeIP with shared CDN IPs, ECH, non-TLS traffic, or traffic that cannot be sniffed. |
| FakeIP template (split-routing certainty first) | Assigns a fake IP to selected domains during DNS resolution, allowing more certain reverse lookup back to the domain during connection handling; suitable for scenarios requiring strong domain-based split routing where RealIP reverse mapping/sniffing is not stable enough. | May trigger browser Local Network Access; fake IPs may contaminate Service Worker/browser caches; missing mappings produce `missing fakeip record`; old mappings may remain after rule changes; IP semantics in ping/traceroute/logs are distorted. |

FakeIP can reduce application-side DNS waiting because it answers address queries without real resolution. Real resolution still occurs at the remote proxy or the direct outbound. For DNS latency alone, prefer `dns.optimistic`, `store_dns`, simpler rules, or a browser-specific mixed/socks/http inbound. Choose FakeIP when deterministic domain recovery is also needed.

If LNA, Service Worker, or cache contamination issues have already appeared in browser scenarios, prefer RealIP TUN or provide a separate mixed/socks/http inbound for the browser, allowing it to pass domain names to the proxy chain rather than continuing to rely on FakeIP.

## 5. Routing Rule Matching Logic

### Rules for Combining Conditions

Within a field, values use OR. Related destination fields (domain/IP), port fields, source-address fields, and source-port fields form OR groups; those groups and other fields combine with AND. Use logical rules for explicit combinations.

```json
{
  "domain_suffix": ["google.com", "youtube.com"],
  "port": [80, 443],
  "network": "tcp",
  "action": "route", "outbound": "proxy"
}
```
Meaning: `(google.com OR youtube.com) AND (port 80 OR 443) AND (TCP)` → proxy

### logical Rules

Use `"type": "logical"` for more complex combinations:

```json
{
  "type": "logical",
  "mode": "or",
  "rules": [
    { "protocol": "dns" },
    { "port": 53 }
  ],
  "action": "hijack-dns"
}
```

### Rule Ordering Pitfalls

The first final action wins. Consider a captured query to a private DNS server, not the automatically intercepted TUN DNS address:

```
❌ Incorrect order:
  Rule: ip_is_private → direct     ← 192.168.1.1:53 matches first
  Rule: port 53 → hijack-dns      ← never reached

✅ Correct order:
  Rule: action=sniff               ← sniff the protocol first
  Rule: port 53 OR protocol dns → hijack-dns  ← handle DNS first
  Rule: ip_is_private → direct     ← only other private IPs go direct
```

Another example (global blocking breaks ordinary direct traffic):
```
❌ Incorrect:
  Rule: reject UDP 443             ← ordinary QUIC is blocked here
  Fallback: direct                 ← connection never reaches fallback

✅ Correct: do not reject UDP 443 globally; scope any workaround to the affected service
```

## 6. auto_route / strict_route / auto_detect_interface

### What auto_route Actually Does

`auto_route` routes eligible traffic through TUN. Check family coverage, exclusions and platform overrides:

- **Linux**: Creates iproute2 policy routing rules (default table 2022, rule priorities starting at 9000), directing matching traffic to the TUN routing table
- **macOS (command line)**: Adds routes through the system routing table (using subnet splitting to avoid overwriting the default route)
- **macOS/iOS/Android (graphical clients)**: Configured through the Network Extension / VpnService API, with routing managed by the system

Avoid loops with `route.auto_detect_interface`, `route.default_interface` or appropriate outbound `bind_interface` where supported.

### What strict_route Means

`strict_route` varies by platform:

**Linux:**
- Makes unsupported networks unreachable; check IPv6 routing and explicit exclusions on the host.
- When neither `strict_route` nor `auto_redirect` is enabled, all ICMP traffic bypasses TUN
- With `auto_redirect` enabled, `strict_route` also controls whether `SO_BINDTODEVICE` traffic (such as Docker) is redirected into sing-box

**Windows:**
- With DNS hijacking, blocks port 53 on other interfaces to limit multihomed DNS leaks. This does not block all encrypted DNS.

**Android and Apple GUI clients:**
- `strict_route` is not implemented. Check the actual VPN routes.

### auto_detect_interface Loop Prevention Mechanism

On supported platforms, `auto_detect_interface` tracks the default interface and binds outbound connections to it unless overridden by `bind_interface`. That interface need not be physical. Verify the actual egress, particularly with another VPN active.

### auto_redirect (Recommended on Linux)

`auto_redirect` builds on `auto_route`, using nftables for more efficient traffic redirection:
- Better performance than tproxy
- Avoids conflicts between TUN and Docker bridges
- Supports automatic compatibility with OpenWrt fw4
- Requires `auto_route`; do not combine with `route.default_mark` or dial `routing_mark`.

## 7. domain_resolver vs dns.rules

Distinguish intercepted queries from explicitly configured dial-time resolution:

| | dns.rules | domain_resolver |
|---|---|---|
| Trigger | DNS queries intercepted by hijack-dns | Outbound resolving a server domain |
| Rules | Full matching through dns.rules | Uses the specified DNS server directly, **bypassing dns.rules** |
| Use cases | App DNS queries | Direct destination or proxy server lookup. A detoured HTTP client may pass the URL hostname upstream. |
| Configuration | `dns.rules` | `domain_resolver` on the outbound or `default_domain_resolver` on route |

An explicit `default_domain_resolver: "local-dns"` resolves proxy node domains independently of DNS split rules. This avoids requiring a connected proxy to resolve its own hostname. A directly connected DNS transport with a hostname needs its own independent `domain_resolver`.

## 8. Choosing a TUN Stack

| Stack | TCP | UDP |
|---|---|---|
| `system` | System | System |
| `gvisor` | Userspace | Userspace |
| `mixed` | System | Userspace |

`mixed` uses the system TCP stack and gVisor UDP stack and remains the template default for 1.14.11. Do not apply the 1.15 stack migration to this release.

## 9. Common Configuration Patterns

### Pattern A: Hosts-Aware Matching
```json
{ "preferred_by": "hosts", "action": "route", "server": "hosts" }
```

### Pattern B: Selective DNS for Blocked Domains

RealIP templates use real DNS split routing by default:

```json
{ "rule_set": "geosite-ru-blocked", "action": "route", "server": "remote-dns" }
```

FakeIP templates insert an address-query rule before remote DNS for the same selected domains:

```json
[
  { "rule_set": "geosite-ru-blocked", "query_type": ["A","AAAA"], "action": "route", "server": "fakeip-dns" },
  { "rule_set": "geosite-ru-blocked", "action": "route", "server": "remote-dns" }
]
```
Both variants use `dns.final: "local-dns"`. Keep AAAA suppression, hosts, Clash overrides, and ad rejection before these rules. FakeIP must not catch unmatched domains or non-address queries.

### Pattern C: "Direct Connections by Domain"
Requires both DNS and routing rules before the blocked-domain rules. In FakeIP templates, put the DNS exception before selective FakeIP too:
```json
{
  "dns": { "rules": [{ "domain_suffix": ["example.com"], "server": "local-dns" }] },
  "route": { "rules": [{ "domain_suffix": ["example.com"], "outbound": "direct" }] }
}
```

### Pattern D: "Split Routing by Service"
```json
{
  "outbounds": [{ "type": "selector", "tag": "google", "outbounds": ["proxy", "direct"] }],
  "route": { "rules": [{ "rule_set": "geosite-google", "outbound": "google" }] }
}
```
Merge entries into the existing arrays; declare `geosite-google` before referencing it. Users can switch this selector through Clash API.

Declare the service rule-set and add a matching DNS rule; otherwise domains absent from `ru-blocked` still use local DNS:

```json
{ "rule_set": "geosite-google", "action": "route", "server": "remote-dns" }
```

In FakeIP mode, optionally precede that rule with a service-scoped address rule:

```json
{ "rule_set": "geosite-google", "query_type": ["A", "AAAA"], "action": "route", "server": "fakeip-dns" }
```

Keep the remote rule for non-address queries and AAAA suppression first. Service overrides precede existing blocked-domain rules in both DNS and routing. Selector changes do not automatically change DNS; a full direct exception requires paired local-DNS/direct rules.

## 10. HTTPDNS and TUN IPv6 Pitfalls

### Problem

Applications can obtain IPs through HTTPDNS outside sing-box DNS. For example, an app may try an IPv6 address over TUN even when the physical uplink cannot reach it. Retries and IPv4 fallback depend on the client and OS.

### IPv4-only policy

On IPv4-only networks, start with the template TUN address. This does not guarantee that IPv6 cannot bypass TUN on other networks:
```json
{ "address": "172.19.0.1/30" }
```

Keep `dns.strategy: "ipv4_only"` and the explicit AAAA-suppression DNS rule. Neither can control addresses obtained through HTTPDNS.

## 11. Proxy Chains (Chained Outbounds / Detour)

Use the `detour` field to chain multiple outbounds. The inner outbound sends traffic through the outer outbound's tunnel.

```
App → sing-box → ShadowTLS (outer) → Shadowsocks (inner) → destination
```

Append both entries to `outbounds` and select `ss-out`. For `2022-blake3-aes-128-gcm`, replace the placeholder with the operator’s Base64-encoded 16-byte key (per key for multi-user credentials). Enable UDP over TCP only with matching server support; preserve its version (default 2).

```json
[
  {
    "type": "shadowtls", "tag": "st-out",
    "server": "example.com", "server_port": 443,
    "version": 3, "password": "st-password",
    "tls": { "enabled": true, "server_name": "example.com", "utls": { "enabled": true, "fingerprint": "chrome" } }
  },
  {
    "type": "shadowsocks", "tag": "ss-out",
    "server": "127.0.0.1", "server_port": 0,
    "method": "2022-blake3-aes-128-gcm", "password": "<base64-key>",
    "detour": "st-out",
    "udp_over_tcp": { "enabled": true }
  }
]
```

For this ShadowTLS wrapping pattern, the outer outbound determines the physical server connection. Do not generalize that to all detours: a normal proxy-to-proxy chain still needs the inner proxy's actual server address and port, which the upstream proxy connects to.

For a normal two-proxy chain `client -> entry-A -> exit-B -> destination`, B keeps its real server address/port and sets `"detour": "entry-A"`; protected routes select B. Entry/exit separation, DNS/download paths, and fail-closed selection are covered in [Russia DPI diagnostics](russia-dpi.md#entryexit-separation-and-fail-closed-chains). The ShadowTLS example above is wrapping, not two distinct public egress hosts.

## 12. Multiplexing (Multiplex / Mux)

Combines multiple logical connections over underlying connections when both ends support the same sing-box multiplex protocol. It is not Xray `mux`/`xmux` and does not turn VLESS into XHTTP. Leave it disabled unless the supplied server profile supports it and a measured need justifies enabling it.

```json
{
  "type": "vless",
  "multiplex": {
    "enabled": true,
    "protocol": "h2mux",
    "max_connections": 4,
    "min_streams": 4
  }
}
```

- Illustrative fragment, not an anti-DPI preset or complete outbound. Use operator-approved values; `h2mux` is the documented default protocol, not a claim that this makes traffic browser HTTP/2.
- `max_connections` and `min_streams` conflict with `max_streams`; do not copy Xray connection lifetime/request-count ranges into these fields.
- `padding` requires compatible server support. Extra padding is not proof of resistance to traffic analysis.
- `brutal` requires matching server support and bandwidth settings; it is not a default censorship workaround.
- The server must also support multiplex; otherwise connections fail. Do not add mux to a Vision profile as an assumed compatible optimization.
- During diagnosis, avoid repeated bulk URLTests/reconnect storms; use a manual selector or pause automated probes for a controlled comparison, then test real traffic. Reports of a fixed handshake threshold do not justify universal pool sizes or timers.
- Source: [1.14.11 multiplex options](https://github.com/SagerNet/sing-box/blob/v1.14.11/docs/configuration/shared/multiplex.md).

## 13. TLS Fragmentation (Anti-DPI)

An optional experiment for simple ClientHello matchers, not an established bypass of the December IP/SNI behavior. Leave disabled by default and compare one change at a time. Outbound TLS options affect a compatible proxy handshake; route options affect routed destination TLS, not the proxy's outer SNI. Reality uses a special handshake path, so do not equate accepting a field with applying it.

### Method A: Outbound TLS Options
```json
{
  "tls": {
    "enabled": true,
    "fragment": true,
    "fragment_fallback_delay": "500ms"
  }
}
```

### Method B: Per Routing Rule (route-options)
```json
{
  "rule_set": "geosite-ru-blocked",
  "action": "route-options",
  "tls_fragment": true,
  "tls_fragment_fallback_delay": "500ms"
}
```

`fragment_fallback_delay` is a wait when segmentation timing cannot be detected, not a retry timeout. Generate at most one outbound TLS method (`fragment` or `record_fragment`) for controlled comparison. This is a policy, not a parser restriction. The `route-options` action rejects `tls_fragment` and `tls_record_fragment` together. Keep 1.14.11 booleans, not 1.15 enums.

## 14. Android Per-App Proxying

Merge one of these fragments into the existing TUN inbound only when requested:

```json
{
  "type": "tun",
  "auto_route": true,
  "include_package": [
    "com.google.android.youtube",
    "org.telegram.messenger"
  ]
}
```

Or exclude selected apps from VPN capture:
```json
{
  "type": "tun",
  "auto_route": true,
  "exclude_package": [
    "com.tencent.mm",
    "com.tencent.mobileqq"
  ]
}
```

Android package lists select VPN coverage, not an outbound. Use `auto_route: true` and one list at most; neither by default. SFA UI overrides can replace the lists. The Google Play build needs Shizuku, root or Xposed for per-app matching. System DNS comes from `netd`; match `package_name` in `route.rules`, not system DNS requests. Under Lockdown, keep apps in the VPN and route approved exceptions to `direct`.

## 15. Network Strategy (Mobile WiFi/Cellular Switching)

Interface strategies require `auto_detect_interface: true` in supported Android/Apple GUI clients. Do not combine explicit `network_strategy` with `bind_interface`, `inet4_bind_address`, `inet6_bind_address` or `tcp_fast_open`. The route default also conflicts with `default_interface`. For Wi-Fi with cellular fallback:

```json
{
  "route": {
    "auto_detect_interface": true,
    "default_network_strategy": "fallback",
    "default_network_type": ["wifi"],
    "default_fallback_network_type": ["cellular"],
    "default_fallback_delay": "100ms"
  }
}
```

| Strategy | Behavior |
|------|------|
| `default` | Uses the default interface or tries specified networks sequentially |
| `hybrid` | Tries eligible networks concurrently; list both `wifi` and `cellular` to include both explicitly |
| `fallback` | Tries preferred networks first and alternatives on failure or timeout |

You can also set `network_strategy`, `network_type`, and `fallback_network_type` in an individual outbound's dial fields.

## 16. Conditional Routing by WiFi SSID

Switch behavior based on the name of the currently connected WiFi network:

```json
{
  "wifi_ssid": ["HomeWiFi", "OfficeWiFi"],
  "action": "route",
  "outbound": "direct"
}
```

Place this before the rules it should override. Other networks continue through the remaining rules, not automatically through a proxy. Pair with a DNS exception when needed. On Android check location permission for SSID access.

## 17. ECH (Encrypted Client Hello)

ECH protects the inner TLS name, not the destination IP, outer name or all metadata. Use only with a compatible server and matching configuration, not Reality. Example outbound fragment:

```json
{
  "tls": {
    "enabled": true,
    "server_name": "example.com",
    "ech": {
      "enabled": true
    }
  }
}
```

Choose one source:
1. **DNS**: `enabled: true` without a static config queries HTTPS records. Use an independent reachable `domain_resolver` or `route.default_domain_resolver` for bootstrap even with an IP endpoint. Missing ECH data can fail the connection.
2. **Inline**: provide `config` as `ECH CONFIGS` PEM lines.
3. **File**: set `config_path` to the matching PEM file.

Keep certificate verification enabled and verify negotiation on the target network.
