# Node Conversion Reference (sing-box 1.14.11)

Target [1.14.11](https://github.com/SagerNet/sing-box/tree/v1.14.11). Use the [official outbound documentation](https://sing-box.sagernet.org/configuration/outbound/) and check version badges before adding fields from rolling docs.

Use this file when converting Clash YAML, V2Ray share information, or manually supplied protocol parameters to sing-box outbounds. Protocol fragments below are not runnable profiles: replace placeholder UUIDs, keys, IDs and passwords with operator values before validation.

## Common Field Mappings

| Clash / Common field | sing-box |
|------------------|----------|
| `server` / `port` | `"server"` / `"server_port"` |
| `tls: true` | `"tls": { "enabled": true }` |
| `servername` / `sni` | `"tls.server_name"` |
| `skip-cert-verify: true` | Unsafe: would disable verification (`tls.insecure`). Request the correct name or trusted certificate instead of copying this automatically. |
| `client-fingerprint` | `tls.utls` with `enabled: true` and a supported fingerprint. A certificate `fingerprint` is neither a uTLS ID nor an SPKI pin. |
| `reality-opts.public-key` | `"tls.reality.public_key"` |
| `reality-opts.short-id` | `"tls.reality.short_id"` |
| `network: ws` | `transport.type: "ws"` unless HTTPUpgrade is explicitly requested (see below) |
| `network: grpc` | `"transport": { "type": "grpc" }` |
| `network: h2` | `"transport": { "type": "http" }` |
| `ws-opts.path` | `"transport.path"` |
| `ws-opts.headers.Host` | `"transport.headers": { "Host": ["..."] }` |
| `grpc-opts.grpc-service-name` | `"transport.service_name"` |

For Reality enable `tls.enabled`, `tls.reality.enabled` and `tls.utls.enabled`. The supplied public key must decode to 32 bytes (unpadded URL-safe Base64); `short_id` is an even number of hex digits up to 16. Never invent missing parameters.

For WebSocket, explicit `transport.headers.Host` wins; otherwise 1.14.11 uses the TLS server name when available, then the server address. IPv6 literals in Host need brackets. Do not change SNI to manufacture a Host header. Preserve additional headers, `max_early_data` and `early_data_header_name`. With Mihomo `ws-opts.v2ray-http-upgrade: true`, use `httpupgrade`, `transport.host` and the supplied path instead. A required HTTPUpgrade fast-open option has no direct equivalent; flag the incompatibility.

An IP endpoint needs no address lookup, but DNS-loaded ECH can still need an independent resolver. Static ECH expects `ECH CONFIGS` PEM, not a bare Base64 value.

## Transport Compatibility Gate

The [1.14.11 transport implementation](https://github.com/SagerNet/sing-box/blob/v1.14.11/option/v2ray_transport.go) supports HTTP, WebSocket, QUIC, gRPC, and HTTPUpgrade. Native Xray **XHTTP/splitHTTP is not supported** in this target.

- If a node requires `xhttp` or `splithttp`, identify the incompatible node and request a supported profile from its operator. Do not rename it to `http`, omit its transport, or silently drop it from a subscription.
- Do not copy Xray `streamSettings`, `xhttpSettings`, `extra`, `xmux`, or `mux` blocks directly into sing-box. Verify each setting's semantics and target support; similarly named multiplexing settings are not automatically equivalent.
- Preserve required authentication, flow, path, host, TLS, and transport semantics. If they cannot be represented, explain the incompatibility rather than producing a runnable-looking partial conversion.
- Client branding is insufficient: verify the application's actual embedded core/version when compatibility is uncertain.

### Choosing a VLESS Alternative to XHTTP

There is **no drop-in XHTTP equivalent** in 1.14.11. The [pinned transport reference](https://github.com/SagerNet/sing-box/blob/v1.14.11/docs/configuration/shared/v2ray-transport.md) defines different wire protocols. A new transport requires a matching server listener/profile; editing only the client cannot convert the existing XHTTP endpoint.

Before switching transports for a December-style failure, identify the stage: gRPC, HTTP/H2, WS, and HTTPUpgrade over TLS still start with an outer ClientHello. Reusing the same filtered IP/SNI pair is not repaired merely by choosing a different HTTP carrier. Use the [stage-based recovery strategy](russia-dpi.md#stage-based-recovery-and-fallback-strategy); the table below is compatibility guidance, not a ranking of proven bypasses.

| Operator-provided profile | sing-box settings | When to consider it / limits |
|---------------------------|-------------------|-----------------------------|
| VLESS gRPC + TLS | `transport.type: "grpc"`, exact `service_name`; TLS SNI and HTTP/2 (`h2`) | First trial when the goal is a supported HTTP/2 carrier. gRPC is not XHTTP's split upload/download, padding, or `xmux`; no equivalent DPI resistance is established. |
| VLESS HTTP/2 + TLS | `transport.type: "http"`, `host` array, `path`, optional matching `method`; TLS/h2 | Only for an explicitly compatible legacy HTTP/H2 server, not XHTTP/splitHTTP. Without TLS this transport uses plain HTTP/1.1. |
| VLESS WebSocket + TLS | `transport.type: "ws"`, exact `path`, optional `headers.Host` | Candidate when offered by the operator/reverse proxy/CDN. A WebSocket upgrade is not an HTTP/2/XHTTP substitute. Preserve early-data settings only when matched by the server. |
| VLESS HTTPUpgrade + TLS | `transport.type: "httpupgrade"`, `host` string, exact `path` | Another server-dependent HTTP upgrade; not WS or XHTTP. Host/path semantics differ from `http`. |
| VLESS TCP + TLS/Reality + Vision | Omit `transport`; supplied TLS/Reality parameters and `flow: "xtls-rprx-vision"` | Retain a working supplied profile; trial alternatives for measured failures. Not universally unusable or universally safe. |

For the ordinary gRPC/HTTP/WS/HTTPUpgrade profiles above, use **no Vision flow** (omit `flow` or use `""`) and require the matching server user to use no Vision too. Do not carry `xtls-rprx-vision` from the TCP example into them. The [Xray VLESS interoperability reference](https://xtls.github.io/en/config/outbounds/vless.html#outboundconfigurationobject) distinguishes ordinary TCP+TLS/Reality Vision from newer Xray-only encryption combinations; those combinations are not permission to invent sing-box fields.

For a new **ordinary TLS** profile, omit `tls.reality`, use the operator's certificate-valid `server_name`, and keep certificate verification enabled. Do not strip Reality from an existing Reality endpoint: that is a different profile. A supplied gRPC+Reality profile needs separate end-to-end compatibility checking against both cores; do not manufacture it by combining the template and this example. Self-steal SNI is server architecture, not a client hostname trick.

For SNI-dependent failures, request an operator-approved alternate TLS/Reality profile; do not replace the name with one from an old measurement table. Ordinary TLS must retain certificate verification. `server_name` is not a WS Host header, and blanking it does not explicitly disable SNI. Reality+ECH is rejected by the target core; ordinary uTLS+ECH is a different case and can be supported. See [SNI/ECH compatibility](russia-dpi.md#sni-ech-and-tls-compatibility) before adding ECH, `disable_sni`, fragmentation, or spoofing.

Required input: address, port, UUID, security mode, SNI, transport and its service name/path/host, no-flow server user, and any required ALPN/fingerprint. Ask only for missing values. No TLS fingerprint, CDN hostname, or transport name guarantees passage through filtering.

Example **outbound only**, for a matching VLESS gRPC+TLS server with service `TunService`, HTTP/2, and no Vision. The documentation address/UUID are illustrative, not a runnable user profile; replace them with operator values. An IP address avoids adding a bootstrap resolver to this fragment.

```json
{
  "type": "vless",
  "tag": "vless-grpc",
  "server": "192.0.2.10",
  "server_port": 443,
  "uuid": "bf000d23-0752-40b4-affe-68f7707a9661",
  "tls": {
    "enabled": true,
    "server_name": "vpn.example.com",
    "alpn": ["h2"]
  },
  "transport": {
    "type": "grpc",
    "service_name": "TunService"
  }
}
```

Check the actual build: the default gRPC implementation and optional standard gRPC implementation differ in performance and keepalive semantics. The official docs say **standard gRPC**, not all gRPC support, is excluded by default. Do not add keepalive timers, `permit_without_stream`, or a fixed mux/padding recipe as anti-DPI defaults. sing-box `multiplex` requires compatible support at both ends and is not Xray `mux`/`xmux`, HTTP/2 transport reuse, or XHTTP emulation; see `cookbook.md`.

Verify the new profile with the matching core, then test handshake, sustained traffic, and required UDP on the affected ISP. If the IP is dropped before TLS, none of these transports repairs that path; see `russia-dpi.md`.

## uTLS and Fingerprint Handling

The [official 1.14.11 TLS documentation](https://github.com/SagerNet/sing-box/blob/v1.14.11/docs/configuration/shared/tls.md#utls) warns against relying on uTLS for censorship resistance. Copying a browser's ClientHello does not reproduce its complete TLS stack or traffic behavior.

`chrome` in the examples is illustrative, not a Russia-wide recommendation. Preserve a supplied supported fingerprint. Do not automatically replace it with `firefox`, `qq`, `random`, or `randomized` based on historical reports. If a fingerprint is unsupported or a legacy value falls back to Chrome, explain that behavior instead of implying faithful conversion. Compare alternatives only as controlled tests on the affected network; see `russia-dpi.md`.

## VLESS

```json
{
  "type": "vless",
  "tag": "node",
  "server": "example.com",
  "server_port": 443,
  "uuid": "uuid",
  "flow": "xtls-rprx-vision",
  "tls": {
    "enabled": true,
    "server_name": "example.com",
    "utls": { "enabled": true, "fingerprint": "chrome" },
    "reality": { "enabled": true, "public_key": "...", "short_id": "..." }
  }
}
```

## VMess

```json
{
  "type": "vmess",
  "tag": "node",
  "server": "example.com",
  "server_port": 443,
  "uuid": "uuid",
  "security": "auto",
  "tls": { "enabled": true, "server_name": "example.com" },
  "transport": {
    "type": "ws",
    "path": "/path",
    "headers": { "Host": ["example.com"] }
  }
}
```

Clash `cipher` maps to sing-box `security`. `alter_id` defaults to 0; a nonzero value indicates a legacy pre-AEAD configuration.

## Shadowsocks

```json
{
  "type": "shadowsocks",
  "tag": "node",
  "server": "example.com",
  "server_port": 8388,
  "method": "2022-blake3-aes-128-gcm",
  "password": "<base64-key>"
}
```

For `2022-blake3-aes-128-gcm`, replace the placeholder with the operator’s Base64-encoded 16-byte key (per key for multi-user credentials). Enable UDP over TCP only with matching server support; preserve its version (default 2).

Clash `plugin: obfs` maps to `plugin: "obfs-local"`. Preserve the supplied `plugin-opts.mode` (`tls` or `http`) and host in `plugin_opts: "obfs=<mode>;obfs-host=<host>"`.

## Trojan

```json
{
  "type": "trojan",
  "tag": "node",
  "server": "example.com",
  "server_port": 443,
  "password": "password",
  "tls": { "enabled": true, "server_name": "example.com" }
}
```

## Hysteria2

```json
{
  "type": "hysteria2",
  "tag": "node",
  "server": "example.com",
  "server_port": 443,
  "password": "<operator-password>",
  "tls": { "enabled": true, "server_name": "example.com" }
}
```

Preserve Mihomo `password` verbatim (including `user:password` when used). Map `obfs` and `obfs-password` to `obfs.type` and `obfs.password` only when supplied. Convert hopping `ports` ranges to `server_ports` (e.g. `["1000:2000"]`) instead of `server_port`, retaining hop intervals. Do not invent bandwidth limits.

## TUIC

```json
{
  "type": "tuic",
  "tag": "node",
  "server": "example.com",
  "server_port": 443,
  "uuid": "uuid",
  "password": "password",
  "congestion_control": "bbr",
  "udp_relay_mode": "native",
  "tls": { "enabled": true, "server_name": "example.com", "alpn": ["h3"] }
}
```

## ShadowTLS + Shadowsocks

Select `ss-via-st` for traffic. The wrapper supplies the physical endpoint. For `2022-blake3-aes-128-gcm`, replace the placeholder with the operator’s Base64-encoded 16-byte key (per key for multi-user credentials). Enable UDP over TCP only with matching server support; preserve its version (default 2).

```json
[
  {
    "type": "shadowtls",
    "tag": "st",
    "server": "example.com",
    "server_port": 443,
    "version": 3,
    "password": "st-password",
    "tls": {
      "enabled": true,
      "server_name": "example.com",
      "utls": { "enabled": true, "fingerprint": "chrome" }
    }
  },
  {
    "type": "shadowsocks",
    "tag": "ss-via-st",
    "method": "2022-blake3-aes-128-gcm",
    "password": "<base64-key>",
    "detour": "st",
    "udp_over_tcp": { "enabled": true }
  }
]
```

## AnyTLS

```json
{
  "type": "anytls",
  "tag": "node",
  "server": "example.com",
  "server_port": 443,
  "password": "password",
  "tls": { "enabled": true, "server_name": "example.com" }
}
```

A standard AnyTLS outbound requires at least `server`, `server_port`, `password`, and `tls`. `padding_scheme` applies to inbound/user-related scenarios and is not a required field for a standard outbound.

1.14.11 also supports optional `client_metadata` and idle-session controls. Preserve these if supplied by the user; do not invent server credentials or metadata.

## Conversion Checks

- Replace every placeholder in the selected template and update selector/URLTest member tags consistently.
- Preserve TLS/SNI, transport, authentication, and detour semantics; do not add unrelated transport features.
- Preserve negotiated UDP framing. For VLESS, omitted `packet_encoding` defaults to XUDP; `""` disables it. `packetaddr` cannot send a domain destination (including a restored FakeIP name). Check resolution and UDP compatibility rather than silently switching encodings.
- For a domain-based proxy server, use a bootstrap `domain_resolver` or the route default that does not depend on the proxy being connected.
- Prefer `action: "reject"` / `hijack-dns` for old special-outbound rules, typed DNS servers, and explicit HTTP clients when importing a full legacy configuration.
- Run `sing-box check -c config.json` with version 1.14.11 after conversion. A valid schema does not prove server reachability or credential correctness.
