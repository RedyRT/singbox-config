# sing-box Configuration Schema Reference (1.14.11)

> Authoritative docs: https://sing-box.sagernet.org/configuration/
> Target: stable 1.14.11. Check version badges in the rolling documentation and confirm uncertain fields against https://github.com/SagerNet/sing-box/tree/v1.14.11/option.

## Target Configuration

| Field / behavior | 1.14.11 policy |
|------------------|---------------|
| Default template | `config-1.14.11-tun-realip.json`; optional `config-1.14.11-tun-fakeip.json` |
| DNS cache isolation | Automatic per transport; omit deprecated `independent_cache` |
| Persistent DNS cache | `cache_file.store_dns: true`; omit `store_rdrc` and its timeout |
| Optimistic cache | `dns.optimistic: true` or an object with `enabled` and `timeout` |
| RealIP domain recovery | `dns.reverse_mapping: true`; route selected blocked domains to remote DNS |
| FakeIP persistence | `cache_file.store_fakeip: true` in the FakeIP variant |
| Hosts fallback | `preferred_by: "hosts"` |
| Remote downloads | Explicit `http_client` or `http_clients` / `route.default_http_client`; omit `download_detour` |
| DNS response matching | Top-level `evaluate`, then `match_response` and a final action |
| TUN DNS | `dns_mode: "hijack"`; supported `stack: "mixed"` |
| Removed services | `ccm` and `ocm` were removed in 1.14.10; use ADE instead |
| Action field parsing | 1.14.11 rejects unknown fields in `route-options`, DNS `route-options`, and `reject` actions |

Do not import 1.15-only fields such as cache-file `buffer_size`/`flush_interval`, TUN `multi_queue`, DNS `dns_server_address`/`dns_search_domain`, or TLS `certificate_sha256`. The rolling 1.15.0 beta deprecations — TUN `stack`, numeric route-action `fallback_delay`, and legacy TLS fragmentation options (`fragment`/`tls_fragment` booleans, `record_fragment`/`tls_record_fragment`) — do not apply to this target; keep `stack: "mixed"` and the 1.14.11 field forms.

## DNS Servers

Each template DNS server has `type`, `tag` and type-specific fields. For a directly dialed remote DNS `server` given as a hostname, specify its own independent `domain_resolver`; the route default alone is insufficient. An IP server can still use a certificate-valid TLS name.

| Type | Default Port | Key Fields |
|------|-------------|------------|
| `udp` | 53 | `server`, `server_port` |
| `tcp` | 53 | `server`, `server_port` |
| `tls` | 853 | `server`, `server_port`, `tls` |
| `https` | 443 | `server`, `server_port`, `path` (/dns-query), `headers`, `tls` |
| `h3` | 443 | `server`, `server_port`, `path`, `headers`, `tls` |
| `quic` | 853 | `server`, `server_port`, `tls` |
| `local` | - | `prefer_go`, `neighbor_domain` — uses system resolver |
| `fakeip` | - | `inet4_range` (example: 198.18.0.0/15), `inet6_range` (example: 2001:2::/48); configure the desired ranges explicitly |
| `dhcp` | - | `interface` |
| `hosts` | - | `path` (default /etc/hosts), `predefined` (domain→IP map) |
| `tailscale` | - | `endpoint` (tag of Tailscale endpoint) |
| `resolved` | - | `service` (tag of resolved service) |

## DNS Rules

Values within a field match with OR. Related destination fields form an OR group, as do port fields and source-address fields; those groups and other fields combine with AND. Use `"type": "logical"` with `"mode": "and"|"or"` for explicit combinations.

### Query Match Fields
`inbound`, `ip_version`, `query_type` (A/AAAA/HTTPS/etc), `query_client_subnet`, `query_dnssec`, `network`, `protocol`, `domain`, `domain_suffix`, `domain_keyword`, `domain_regex`, `source_ip_cidr`, `source_ip_is_private`, `source_mac_address`, `source_hostname`, `port`, `port_range`, `process_name`, `process_path`, `package_name`, `package_name_regex`, `clash_mode`, `network_type`, `wifi_ssid`, `rule_set`, `preferred_by`, `invert`

### Response Matching

Use a preceding top-level `evaluate` action and `match_response: true` for the latest untagged response, or `match_response: "tag"` for a tagged evaluation. Match with `ip_cidr`, `ip_is_private`, `ip_accept_any`, `response_rcode`, `response_answer`, `response_ns`, or `response_extra`.

Do not mix legacy DNS rule-action `strategy`, `rule_set_ip_cidr_accept_empty` or legacy address filtering with `query_type`, `ip_version` or modern response matching. Without `match_response`, this includes `ip_cidr`, `ip_is_private`, `ip_accept_any` and destination filters using IP-only rule-sets. Evaluate with a real DNS server first. Global `dns.strategy`, `domain_resolver.strategy` and route `resolve.strategy` remain supported. Set `preferred_by` and `server` to the actual hosts transport tag for hosts fallback.

### DNS Rule Actions
- `"action": "route"` — route to `server` (required); options include `disable_cache`, `disable_optimistic_cache`, `rewrite_ttl`, `timeout`, `client_subnet`, `remove_client_subnet`, and `speculative`.
- `"action": "route-options"` — set query options without terminating matching; supports the cache, TTL, timeout, and subnet options above.
- `"action": "reject"` — intercepted DNS gets REFUSED by default; `method: "drop"` silently discards the request. Do not combine `drop` with `no_drop: true`.
- `"action": "predefined"` — returns a predefined response: `rcode` (NOERROR/NXDOMAIN/SERVFAIL/REFUSED), `answer`/`ns`/`extra` (DNS record text)
- `"action": "evaluate"` — sends a query to `server`, optionally tags its response with `tag`, and continues rule matching. Only allowed at the top level.
- `"action": "respond"` — returns an evaluated response; requires a preceding top-level evaluation.
- `race: true` on route/respond/reject/predefined rules requires response matching and allows pending evaluations to compete; `speculative` can send a subsequent query while races are pending. Keep ordinary sequential rules unless the user needs advanced DNS racing.
- In 1.14.11, DNS `route-options` and `reject` actions reject unknown fields; include only documented fields.

## Route Rules

### Match Fields
`inbound`, `ip_version`, `network` (tcp/udp/icmp), `protocol`, `client`, `domain`, `domain_suffix`, `domain_keyword`, `domain_regex`, `source_ip_cidr`, `source_ip_is_private`, `ip_cidr`, `ip_is_private`, `source_port`, `port`, `port_range`, `process_name`, `process_path`, `process_path_regex`, `package_name`, `user`, `user_id`, `clash_mode`, `network_type`, `network_is_expensive`, `wifi_ssid`, `wifi_bssid`, `rule_set`, `rule_set_ip_cidr_match_source`, `invert`

In 1.14.11 exact `process_name` and `process_path` matches ignore case on Windows and macOS, but are case-sensitive on Linux. Do not extend this to regexes or Android package names. Process rules trigger lookup; `route.find_process` enables it for logging even without such rules.

### Final Actions
- `"action": "route"` — `outbound` (required) + route-options fields
- `"action": "reject"` — before sniff on TUN, `default` sends TCP RST or ICMP unreachable; `drop` discards and `reply` answers ICMP echo only. Established and non-TUN connections are closed. `no_drop: true` conflicts with `drop`.
- `"action": "hijack-dns"` — redirect DNS to sing-box DNS module (no fields)
- `"action": "bypass"` — kernel-level bypass (Linux auto_redirect pre-match); outside pre-match, routes to the specified outbound or skips the rule when none is set.

### Non-Final Actions (processing continues to next rule)
- `"action": "sniff"` — protocol detection. `sniffer` (list), `timeout` (300ms)
- `"action": "resolve"` — DNS resolve. `server`, `strategy`, `disable_cache`, `disable_optimistic_cache`, `rewrite_ttl`, `timeout`, `client_subnet`
- `"action": "route-options"` — set options: `override_address`, `override_port`, `udp_connect`, `udp_timeout`, `tls_fragment`, `tls_record_fragment`
- In 1.14.11, `route-options` and `reject` actions reject unknown fields; include only documented fields.

## TUN Inbound

```json
{
  "type": "tun",
  "tag": "tun-in",
  "address": ["172.19.0.1/30"],
  "mtu": 9000,
  "auto_route": true,
  "dns_mode": "hijack",
  "strict_route": true,
  "stack": "mixed",
  "platform": {
    "http_proxy": {
      "enabled": true,
      "server": "127.0.0.1",
      "server_port": 2080,
      "bypass_domain": [],
      "match_domain": []
    }
  }
}
```

Key fields:
- `address`: TUN interface addresses (IPv4/IPv6 prefixes)
- `auto_route`: Routes eligible traffic through TUN, subject to address families, platform policy and exclusions. Use `route.auto_detect_interface`, `route.default_interface` or appropriate outbound `bind_interface` to avoid routing back into TUN.
- `strict_route`: Meaning varies by platform:
  - **Linux**: Adds UNREACHABLE rules for address families not configured on TUN (e.g. no IPv6 address configured → IPv6 traffic immediately produces an error rather than leaking to the physical interface). When neither strict_route nor auto_redirect is enabled, ICMP does not go through TUN. When auto_redirect is enabled, this also controls whether `SO_BINDTODEVICE` traffic is redirected.
  - **Windows**: Blocks port 53 outside TUN with DNS hijack and makes unsupported networks unreachable. It does not turn encrypted DNS into intercepted plain DNS.
  - **Android and Apple GUI clients**: Not implemented. Verify effective VPN routes separately.
- `stack`: `system` (system stack), `gvisor` (userspace), `mixed` (system TCP + gvisor UDP; template default). Supported in 1.14.11; the rolling 1.15.0 deprecation does not apply.
- `dns_mode`: `disabled`, `native`, or `hijack`; defaults to `hijack` with `auto_route`, otherwise `disabled`.
- `dns_address`: When omitted, the next address after the first TUN address of each family gets automatic `hijack-dns` handling. Explicit addresses need matching hijack rules. Linux host queries to its own interface addresses (e.g. `127.0.0.53`) are not hijacked.
- `include_mac_address` / `exclude_mac_address`: Linux MAC filtering with `auto_route` and `auto_redirect`.
- `udp_mapping`, `udp_filtering`, `udp_nat_max`: Shared UDP NAT controls; see the official UDP NAT reference.
- `platform.http_proxy`: Configures a system HTTP proxy through supported platform integrations. A separate listening proxy is required.
- `auto_redirect`: Recommended Linux nftables routing with `auto_route`; conflicts with `route.default_mark` and dial `routing_mark`.

## Mixed Inbound

```json
{
  "type": "mixed",
  "tag": "mixed-in",
  "listen": "127.0.0.1",
  "listen_port": 2080,
  "users": [],
  "set_system_proxy": false
}
```

Combined HTTP + SOCKS5 proxy. An empty users list disables authentication; local applications can connect. Platform implementations of `set_system_proxy`:
- **macOS**: Calls `networksetup` to set web/secure web/SOCKS proxies (a regular user is sufficient; root is not required; monitors network interface changes and updates automatically)
- **Windows**: Sets the system proxy through the WinINet API
- **Linux (GNOME/KDE)**: Sets it through `gsettings` (GNOME) or `kwriteconfig5/6` (KDE). When running as root, the `SUDO_USER` environment variable is required to switch to the actual user for execution. Servers without a desktop environment are not supported.
- **Android**: Requires root, system (adb), or rish privileges; sets it through `settings put global http_proxy`
- **Other platforms**: Not supported

## Outbound Types

### Proxy Protocols (Summary)

The fragments below contain placeholders, not runnable credentials. Match the supplied server profile; do not infer optional features from an example.

| Type | Key Fields | Notes |
|------|-----------|-------|
| `vless` | `server`, `server_port`, `uuid`, `flow`, `tls`, `transport` | `flow: "xtls-rprx-vision"` for XTLS |
| `vmess` | `server`, `server_port`, `uuid`, `security`, `tls`, `transport` | `alter_id`, `packet_encoding` |
| `shadowsocks` | `server`, `server_port`, `method`, `password` | `plugin`, `multiplex` |
| `trojan` | `server`, `server_port`, `password`, `tls`, `transport` | `multiplex` |
| `hysteria2` | `server`, `server_port`, `password`, `tls` | `obfs`, `up_mbps`, `down_mbps` |
| `hysteria` | `server`, `server_port`, `auth_string`, `tls` | legacy; prefer hysteria2 |
| `tuic` | `server`, `server_port`, `uuid`, `password`, `tls` | `congestion_control` |
| `shadowtls` | `server`, `server_port`, `version`, `password`, `tls` | must chain via `detour` |
| `anytls` | `server`, `server_port`, `password`, `tls` | outbound does not require `padding_scheme` |
| `http` | `server`, `server_port` | `username`, `password`, `tls` |
| `socks` | `server`, `server_port` | `version`, `username`, `password` |
| `ssh` | `server`, `server_port`, `user` | `private_key`, `password` |

### Proxy Protocol Details

**Hysteria2:**
```json
{
  "type": "hysteria2",
  "tag": "hy2-out",
  "server": "example.com",
  "server_port": 443,
  "password": "your-password",
  "obfs": { "type": "salamander", "password": "obfs-password" },
  "up_mbps": 100, "down_mbps": 200,
  "tls": { "enabled": true, "server_name": "example.com" }
}
```
- `server_ports` ([]string): port hopping, e.g. `["1000:2000", "3000"]`
- `hop_interval` (Duration): port hop interval, default `30s`

**TUIC:**
```json
{
  "type": "tuic",
  "tag": "tuic-out",
  "server": "example.com",
  "server_port": 443,
  "uuid": "your-uuid",
  "password": "your-password",
  "congestion_control": "bbr",
  "udp_relay_mode": "native",
  "zero_rtt_handshake": false,
  "tls": { "enabled": true, "server_name": "example.com", "alpn": ["h3"] }
}
```
- `congestion_control`: `cubic` (default), `bbr`, `new_reno`
- `udp_relay_mode`: `native` (default), `quic`

**ShadowTLS:**
```json
{
  "type": "shadowtls",
  "tag": "st-out",
  "server": "example.com",
  "server_port": 443,
  "version": 3,
  "password": "your-password",
  "tls": { "enabled": true, "server_name": "www.microsoft.com", "utls": { "enabled": true, "fingerprint": "chrome" } }
}
```
ShadowTLS wraps another protocol. Select the inner Shadowsocks outbound, not the wrapper. For `2022-blake3-aes-128-gcm`, replace the placeholder with the operator’s Base64-encoded 16-byte key (per key for multi-user credentials). Enable UDP over TCP only with matching server support; preserve its version (default 2).
```json
{ "type": "shadowsocks", "tag": "ss-inner", "method": "2022-blake3-aes-128-gcm", "password": "<base64-key>", "detour": "st-out", "udp_over_tcp": { "enabled": true } }
```

**AnyTLS:**
```json
{
  "type": "anytls",
  "tag": "anytls-out",
  "server": "example.com",
  "server_port": 443,
  "password": "your-password",
  "tls": { "enabled": true, "server_name": "example.com" },
  "idle_session_check_interval": "30s",
  "idle_session_timeout": "2m",
  "min_idle_session": 2
}
```

### Special Outbounds
| Type | Fields | Notes |
|------|--------|-------|
| `direct` | - | Direct connection; does not support `detour` |
| `selector` | `outbounds` (required), `default`, `interrupt_exist_connections` | Manual switch (Clash API) |
| `urltest` | `outbounds` (required), `url`, `interval`, `tolerance`, `idle_timeout` | Auto-select by latency |
| `block` | - | Still available; use `"action": "reject"` for ordinary rule blocking, reserve `type: "block"` for selector blocking choices |

### Endpoints (not outbounds — separate `endpoints` array)

**WireGuard:**
```json
{
  "type": "wireguard",
  "tag": "wg-ep",
  "address": ["10.0.0.2/32"],
  "private_key": "your-private-key",
  "peers": [{
    "address": "wg.example.com",
    "port": 51820,
    "public_key": "peer-public-key",
    "pre_shared_key": "optional",
    "allowed_ips": ["0.0.0.0/0"]
  }],
  "mtu": 1408,
  "workers": 2
}
```
Goes in top-level `"endpoints": [...]`, not `"outbounds"`. Routable as outbound by tag.

## Dial Fields (shared by outbounds + DNS servers)

- `detour`: Upstream outbound tag. The upstream controls socket settings; an explicit `domain_resolver` can still resolve the server name before passing it upstream.
- `domain_resolver`: DNS server tag or an object with `server`, `strategy`, and optional cache, TTL, subnet, and query-timeout options.
- `bind_interface`: Network interface to bind
- `inet4_bind_address` / `inet6_bind_address`: IPv4/IPv6 address to bind
- `routing_mark`: Linux netfilter routing mark (supports integers and hexadecimal strings such as `"0x1234"`)
- `reuse_addr`: Reuse the listening address
- `netns`: Network namespace (Linux only)
- `connect_timeout`: Connection timeout (Duration)
- `tcp_fast_open`: Enable TFO (bool)
- `tcp_multi_path`: Enable MPTCP (bool)
- `disable_tcp_keep_alive`: Disable TCP Keep-Alive
- `tcp_keep_alive`: Initial Keep-Alive period (default `5m`)
- `tcp_keep_alive_interval`: Keep-Alive interval (default `75s`)
- `udp_fragment`: Enable UDP fragmentation
- `network_strategy`: `default` (sequential), `hybrid` (parallel), `fallback` (preferred then alternative). Interface strategies require `auto_detect_interface: true` in supported Android/Apple GUI clients. Do not combine explicit `network_strategy` with `bind_interface`, `inet4_bind_address`, `inet6_bind_address` or `tcp_fast_open`.
- `network_type` / `fallback_network_type`: `wifi`, `cellular`, `ethernet`, `other` (1.11.0+)
- `fallback_delay`: Delay before trying fallback network (default `300ms`)

## Multiplex (smux/h2mux)

Multiplexes multiple connections over a single TCP stream. Supported by: shadowsocks, vmess, vless, trojan.

```json
{
  "type": "vless",
  "multiplex": {
    "enabled": true,
    "protocol": "h2mux",
    "max_connections": 4,
    "min_streams": 4,
    "max_streams": 0,
    "padding": true,
    "brutal": { "enabled": true, "up_mbps": 50, "down_mbps": 100 }
  }
}
```
- `protocol`: `smux`, `yamux`, `h2mux` (default `h2mux`)
- `brutal`: TCP Brutal congestion control (requires server support)
- `padding`: randomize packet sizes to resist traffic analysis
- `max_connections` and `max_streams` are mutually exclusive; `min_streams` and `max_streams` are mutually exclusive

## UDP over TCP

Wrap UDP in TCP for protocols/networks that don't support UDP. Supported by: shadowsocks, socks.

```json
{ "udp_over_tcp": { "enabled": true, "version": 2 } }
```

## TLS Options (outbound)

```json
{
  "enabled": true,
  "server_name": "example.com",
  "insecure": false,
  "alpn": ["h2", "http/1.1"],
  "min_version": "1.2",
  "utls": { "enabled": true, "fingerprint": "chrome" },
  "reality": { "enabled": true, "public_key": "...", "short_id": "..." },
  "handshake_timeout": "15s"
}
```

### ECH (Encrypted Client Hello)
Protects the inner ClientHello name when ECH is actually negotiated with a compatible server; it does not hide the destination IP or all outer-handshake metadata. Keep TLS certificate verification enabled. Two configuration modes:
- **Static config**: `config` is an `ECH CONFIGS` PEM line array; alternatively use `config_path: "ech.pem"` to read a PEM file. It must match the server's ECH private key.
- **DNS query**: enable ECH and omit both static fields; query HTTPS records for `server_name`, optionally overriding the queried domain with `query_server_name`. The target uses `domain_resolver` / `route.default_domain_resolver` for this query, including when the proxy server address is an IP. Bootstrap must not depend on the connection being established.
- Ordinary Go TLS and supported uTLS builds have ECH support; **Reality+ECH is rejected**. Native `apple`/`windows` engines do not support ECH. DNS-over-HTTPS alone does not encrypt the subsequent ClientHello.
- `disable_sni` is a separate ordinary-TLS option requiring a server that works without SNI while retaining name verification; it is not achieved by blanking `server_name`, and it is not a Reality bypass. See [SNI/ECH compatibility](russia-dpi.md#sni-ech-and-tls-compatibility).

### TLS Fragment
Optional controlled experiment for a compatible outer TLS profile, not a guaranteed DPI bypass; leave disabled by default:
- `"fragment": true` on TLS options: fragment the TLS handshake
- `"fragment_fallback_delay"`: fallback wait when the segmentation delay cannot be detected automatically (default `"500ms"`)
- `"record_fragment": true`: split the handshake across TLS records; the official documentation suggests trying this before packet fragmentation for simple plaintext matchers
- Generate at most one outbound TLS method (`fragment` or `record_fragment`) for controlled comparison. This is a policy, not a parser restriction. The `route-options` action rejects `tls_fragment` and `tls_record_fragment` together. Keep 1.14.11 booleans, not 1.15 enums.

For destination traffic, place a `route-options` rule before the matching final action:
```json
{ "action": "route-options", "tls_fragment": true, "tls_fragment_fallback_delay": "500ms" }
```
Outbound `tls` settings concern the proxy handshake; route actions concern routed destination traffic. They are not interchangeable fixes for an outer SNI failure. Reality has a special handshake path; configuration acceptance alone does not prove a fragmentation option takes effect. Verify with a controlled capture.

The default TLS engine is `go`. Native `apple` / `windows` engines have platform and feature restrictions; use the default engine for Reality/uTLS/ECH/fragmentation. `handshake_timeout` defaults to `15s`. Optional `spoof` / `spoof_method` require supported desktop platforms and elevated privileges; consult the official TLS reference when requested.

### uTLS Fingerprints
Available: `chrome`, `firefox`, `edge`, `safari`, `360`, `qq`, `ios`, `android`, `random`, `randomized`

## V2Ray Transport Options

| Type | Key Fields |
|------|-----------|
| `http` | `host` ([]string), `path`, `method`, `headers`, `idle_timeout`, `ping_timeout` |
| `ws` | `path`, `headers`, `max_early_data`, `early_data_header_name` |
| `grpc` | `service_name`, `idle_timeout`, `ping_timeout`, `permit_without_stream` |
| `httpupgrade` | `host`, `path`, `headers` |
| `quic` | (no additional fields, requires QUIC TLS) |

For WebSocket, explicit `transport.headers.Host` wins; otherwise 1.14.11 uses the TLS server name when available, then the server address. IPv6 literals in Host need brackets. Do not change SNI to manufacture a Host header.

## Rule-Set

1.14.11 remote rule-set:

```json
{
  "type": "remote",
  "tag": "geosite-ru-blocked",
  "format": "binary",
  "url": "https://raw.githubusercontent.com/runetfreedom/russia-v2ray-rules-dat/release/sing-box/rule-set-geosite/geosite-ru-blocked.srs",
  "http_client": "rule-set-proxy",
  "update_interval": "6h"
}
```

Formats: `source` (JSON, larger) or `binary` (SRS, smaller+faster).
Types: `remote` (URL download), `local` (file path), `inline` (embedded rules).
Define top-level `http_clients` plus `route.default_http_client`, or a per-rule-set HTTP client. Avoid the deprecated implicit default and `download_detour`.

```json
{
  "http_clients": [{ "tag": "rule-set-proxy", "detour": "proxy" }],
  "route": { "default_http_client": "rule-set-proxy" }
}
```

`rule_set[].http_client` accepts a shared tag or an inline object. Default engine is `go`, default HTTP version is `2`; versions `1` and `3` are also supported. `initial_path` seeds a remote rule-set without cached data. With multiple tags, include `{tag}` in the URL or local path and in `initial_path` if specified.

## Experimental

### Cache File
1.14.11 RealIP:

```json
{
  "enabled": true,
  "store_dns": true
}
```

1.14.11 FakeIP:

```json
{
  "enabled": true,
  "store_dns": true,
  "store_fakeip": true
}
```

- `store_fakeip`: Persists fakeip mappings so they are not lost after a restart (otherwise, "missing fakeip record" is reported)
- `store_dns`: DNS cache persistence. Combined with `dns.optimistic`, it can reduce latency for repeated queries.
- Omit deprecated `store_rdrc` together with its associated `rdrc_timeout`.
- `cache_id` does not isolate FakeIP records. Use separate `cache_file.path` values for profiles needing separate mappings; changing ranges can invalidate shared records.

### Clash API
```json
{
  "external_controller": "127.0.0.1:9091",
  "external_ui": "ui",
  "secret": "",
  "default_mode": "Rule"
}
```

The templates expose Clash API only on `127.0.0.1:9091`. An empty `secret` allows other local apps to control it. Recommend authentication on shared devices; never expose it to the LAN without protection. If the `external_ui` directory is empty, the UI can download automatically via the default outbound unless `external_ui_download_detour` is set. This is separate from rule-set downloads.

## Route Top-Level Fields

```json
{
  "route": {
    "rules": [],
    "rule_set": [],
    "final": "direct",
    "auto_detect_interface": true,
    "default_domain_resolver": "local-dns",
    "default_http_client": "rule-set-proxy"
  }
}
```

- `final`: Default outbound when no rule matches
- `auto_detect_interface`: Bind to the detected default interface where supported, unless overridden by `bind_interface`
- `default_domain_resolver`: Fallback resolver for outbound server names, not a replacement for a directly dialed DNS transport’s own bootstrap resolver.
- `default_http_client`: String tag of a top-level HTTP client for remote rule-set downloads. Inline objects belong on `rule_set[].http_client` only.

## DNS Top-Level Fields

1.14.11 RealIP (server definitions and rules omitted here):

```json
{
  "dns": {
    "servers": [],
    "rules": [],
    "final": "local-dns",
    "strategy": "ipv4_only",
    "reverse_mapping": true,
    "optimistic": true
  }
}
```

- `final`: Default DNS server when no rule matches
- `strategy`: `prefer_ipv4`, `prefer_ipv6`, `ipv4_only`, `ipv6_only`
- `reverse_mapping`: TTL-bound real A/AAAA answers only. No HTTPS address hints or separate ECH public-name tracking. Shared IPs and sniffed outer names can misidentify domains. Use proxied DNS for selected names.
- `optimistic`: Serves expired responses while refreshing in the background, within a timeout window. `true` uses `3d`; alternatively use `{"enabled": true, "timeout": "3d"}`. Conflicts with `disable_cache` and `disable_expire`.
- `timeout`: Default DNS query timeout, `10s`; overridable by DNS rule actions and `domain_resolver.timeout`.
- For IPv4-only application DNS, put `{"query_type":"AAAA","action":"predefined","rcode":"NOERROR"}` before other DNS rules. Do not treat global lookup strategy as a universal raw-query filter.

## Route-Options Action Fields

Non-final action that sets per-connection options without selecting an outbound:
```json
{
  "action": "route-options",
  "override_address": "1.2.3.4",
  "override_port": 443,
  "network_strategy": "fallback",
  "fallback_delay": "300ms",
  "udp_disable_domain_unmapping": false,
  "udp_connect": true,
  "udp_timeout": "5m",
  "tls_fragment": true,
  "tls_fragment_fallback_delay": "500ms"
}
```
- `tls_fragment` and `tls_record_fragment` are **bool** values and are **mutually exclusive**
- `tls_fragment_fallback_delay`: Fallback wait when segmentation timing cannot be detected (default `500ms`)
- `fallback_delay`: Use a duration string such as `"300ms"`. In 1.14.11 the [compatibility parser](https://github.com/SagerNet/sing-box/blob/v1.14.11/option/rule_action.go#L185-L207) interprets numeric `300` as **300 nanoseconds**, not milliseconds. The interface example requires supported Android/Apple GUI networking and `route.auto_detect_interface`.
- 1.14.11 rejects unknown fields in the `route-options` action object.
- `udp_disable_domain_unmapping`: Do not send mapped domain names in UDP responses
- `udp_timeout`: Connection timeout (default 10s for DNS/NTP/STUN, 30s for QUIC/DTLS)

## NTP

```json
{
  "ntp": {
    "enabled": true,
    "server": "time.apple.com",
    "server_port": 123,
    "interval": "30m",
    "write_to_system": false
  }
}
```
Useful for TLS certificate validation when system clock is unreliable (embedded devices).

## Certificate

```json
{
  "certificate": {
    "store": "system",
    "certificate": [],
    "certificate_path": []
  }
}
```
- `store`: `system` (default), `mozilla`, `chrome`, `none`
- Custom CA certificates for self-signed proxy servers

## TUN Platform Options

### platform.http_proxy

This TUN option configures an HTTP proxy through platform integration (Apple Network Extension, Android VpnService or supported Windows/Linux daemon). Do not rely on it in plain `sing-box run`; use a listening `mixed` or `http` inbound with `set_system_proxy` where supported.

```json
{
  "type": "tun",
  "platform": {
    "http_proxy": {
      "enabled": true,
      "server": "127.0.0.1",
      "server_port": 2080,
      "bypass_domain": ["localhost", "internal.corp.com"],
      "match_domain": ["specific-app.com"]
    }
  }
}
```

| Field | Description |
|------|------|
| `enabled` | Enable the system HTTP proxy (default `false`) |
| `server` | Proxy address (usually `127.0.0.1` with a listening `mixed` or `http` inbound) |
| `server_port` | Proxy server port |
| `bypass_domain` | Domains that bypass the proxy. **Apple platforms match suffixes** (`example.com` matches `api.example.com`) |
| `match_domain` | Domains that use the proxy. **Supported only by Apple GUI clients**; ignored on other platforms |

**Note:** HTTP and HTTPS use the same proxy server (in the Apple implementation, `httpServer` and `httpsServer` point to the same address).

### macOS TUN Permission Model

| Method | Permissions | Description |
|------|------|------|
| **SFM GUI client** | No root required (Network Extension) | Apple developer entitlement `packet-tunnel-provider`; the system kernel creates the TUN device |
| **SFM.System standalone mode** | No root required (System Extension) | Requires the user to approve installation in System Settings; runs outside the app sandbox |
| **Command-line `sing-box run`** | Requires **sudo** | Creates the utun device directly through the `com.apple.net.utun_control` socket |

### Android Per-App Proxy

```json
{
  "type": "tun",
  "auto_route": true,
  "include_package": ["com.android.chrome"]
}
```
- Android package lists select VPN coverage, not an outbound. Use `auto_route: true` and one list at most; neither by default. SFA UI overrides can replace the lists. The Google Play build needs Shizuku, root or Xposed for per-app matching. System DNS comes from `netd`; match `package_name` in `route.rules`, not system DNS requests. Under Lockdown, keep apps in the VPN and route approved exceptions to `direct`.
- For the complete TUN inbound, retain the template address and DNS options.
- `include_uid` / `exclude_uid` / `include_uid_range` / `exclude_uid_range`: Linux UID-based filtering
- `route_address` / `route_exclude_address`: IP-based split tunneling

## Removed and Deprecated Features

- **Removed in 1.14.10:** top-level `services` entries with `type: "ccm"` (Claude Code Multiplexer) or `type: "ocm"` (OpenAI Codex Multiplexer) now fail at decode with an explicit removal error; the official note says to use ADE instead. Do not generate or migrate these services. The `with_ccm` and `with_ocm` build tags were removed as well.
- **Deprecated in 1.14.0 (scheduled for removal in 1.16.0):** legacy remote rule-set `download_detour`; implicit default HTTP client; inline ACME options (`tls.acme`); legacy DNS rule-action `strategy`; `rule_set_ip_cidr_accept_empty`; `independent_cache`; `store_rdrc` (also omit its timeout); and legacy DNS address-filter fields (`ip_cidr`, `ip_is_private` without `match_response`). Use the explicit replacements described above and omit them.
- **Removed before 1.14.11:** legacy DNS server formats and the top-level `dns.fakeip` block (removed in 1.14.0); legacy special `dns` outbound, legacy inbound fields, destination-override fields in direct outbound, WireGuard outbound, and legacy ECH fields (removed earlier). Do not import these.
- **Not active in 1.14.11:** the rolling 1.15.0 beta deprecations for TUN `stack`, numeric route-action `fallback_delay`, and legacy TLS fragmentation options (`fragment`/`tls_fragment` booleans, `record_fragment`/`tls_record_fragment`). Keep the 1.14.11 forms documented here.

## Official References

- https://sing-box.sagernet.org/migration/
- https://sing-box.sagernet.org/configuration/dns/
- https://sing-box.sagernet.org/configuration/dns/rule/
- https://sing-box.sagernet.org/configuration/dns/rule_action/
- https://sing-box.sagernet.org/configuration/inbound/tun/
- https://sing-box.sagernet.org/configuration/shared/http-client/
- https://sing-box.sagernet.org/configuration/experimental/cache-file/
- https://sing-box.sagernet.org/configuration/shared/tls/
- https://sing-box.sagernet.org/configuration/endpoint/wireguard/
- https://sing-box.sagernet.org/deprecated/
