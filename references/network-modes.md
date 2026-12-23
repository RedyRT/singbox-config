# Network Modes and Platform Behavior (1.14.11)

Official references: [TUN](https://sing-box.sagernet.org/configuration/inbound/tun/) and [mixed inbound](https://sing-box.sagernet.org/configuration/inbound/mixed/). Check version badges; the TUN stack changes documented for 1.15 do not apply to this target.

## Mode Selection

| Mode | Use case | Limitations |
|------|----------|------|
| TUN/VPN | Default. Captures traffic covered by VPN routes and app policy | CLI TUN usually requires elevated privileges; check IPv6 and platform exclusions |
| system proxy | mixed inbound + `set_system_proxy`; suitable for lightweight command-line proxying | Captures only applications that honor the system proxy; application DNS is not controlled by sing-box |
| manual mixed/socks/http | Manually configure a proxy in a browser or individual application | Affects only applications explicitly configured to use the proxy |

System proxy and manual mixed/http modes do not use FakeIP as their core path because application DNS is not hijacked by TUN.

## Platform Notes

### macOS (SFM) / Android (SFA) / iOS (SFI)

- VPN is implemented through Network Extension / VPN APIs, without root access.
- Start with only TUN. Apps outside the VPN or using their own secure DNS may not follow the expected policy.
- `auto_detect_interface: true` helps avoid routing loops on supported systems. Check outbound bindings and platform-managed VPN bypass.
- `stack: "mixed"` provides the best compatibility.
- `dns_mode: "hijack"` makes TUN DNS handling explicit. With no `dns_address`, the next address after the first TUN address of each family is used; custom addresses require corresponding DNS hijack route rules.
- Check the effective configuration: `strict_route` is not implemented by Android and Apple GUI clients. Verify DNS, IPv6 and app coverage separately.

SFM sets the system proxy only when the configuration contains `platform.http_proxy.enabled: true` and preferences allow it.

## `set_system_proxy` vs `platform.http_proxy`

| | `set_system_proxy` | `platform.http_proxy` |
|---|---|---|
| Configuration location | mixed/http inbound field | TUN inbound's `platform` block |
| Implementation | System proxy settings | Platform integration, e.g. Apple Network Extension or Android VpnService |
| Use case | Command-line `sing-box run` | SFM/SFA/SFI or supported Windows/Linux daemon |
| TUN dependency | None | Requires a TUN inbound |
| Command-line support | Supported | Do not rely on it taking effect in the CLI; primarily consumed by GUI clients' PlatformInterface |

`platform.http_proxy` is not a proxy server; it only tells the system the proxy address. The actual proxy server is still provided by a mixed/http inbound. When using `platform.http_proxy`, also add a mixed/http inbound.

## Minimal System Proxy Structure

A system proxy configuration uses a mixed inbound, without a TUN inbound, DNS hijacking, or FakeIP:

```json
{
  "inbounds": [
    {
      "type": "mixed",
      "tag": "mixed-in",
      "listen": "127.0.0.1",
      "listen_port": 2080,
      "set_system_proxy": true
    }
  ],
  "route": {
    "auto_detect_interface": true,
    "default_domain_resolver": "local-dns"
  }
}
```

1.14.11 system proxy configurations use `http_clients` + `route.default_http_client` or per-rule-set `http_client`. Omit deprecated `download_detour` and the implicit default HTTP client.

The snippet is a structural fragment: retain the RealIP template's DNS server definitions, actual proxy outbounds, selectors, and rule-sets. Remove the TUN inbound and its catch-all DNS hijack rules when adapting it. For manual proxy use, omit `set_system_proxy` or set it to `false`; configure the application to use the listening address and port. Do not carry FakeIP into a mode without TUN interception.

### Local Listener Access Control

The examples above and below have no authentication. Loopback prevents LAN exposure, not access by other local apps; an application excluded from TUN may still connect explicitly to this proxy. Prefer TUN-only without extra listeners when they are unnecessary. Inspect GUI-created local proxies separately from the JSON.

When local-app isolation is required and the consuming application supports authentication, add a nonempty `users` array to the mixed/socks/http inbound, with `username` and a unique `password`; configure those credentials in the consuming application. [Mixed inbound documentation](https://sing-box.sagernet.org/configuration/inbound/mixed/) specifies that an empty user list requires no authentication. Do not insert example/shared passwords in a final configuration. Verify the actual application's proxy-auth support before combining this with system proxy or `platform.http_proxy`; the OS proxy setting does not automatically provision credentials. Authentication is not protection against privileged local software.

## Optional `platform.http_proxy`

Not needed by default. Add it only in these scenarios:

- A specific application honors only the system HTTP proxy and does not use TUN routing.
- You need `bypass_domain` / `match_domain` support provided by Apple GUI clients.

```json
{
  "platform": {
    "http_proxy": {
      "enabled": true,
      "server": "127.0.0.1",
      "server_port": 2080,
      "bypass_domain": ["example.com"],
      "match_domain": ["specific-app.com"]
    }
  }
}
```

Also add:

```json
{ "type": "mixed", "tag": "mixed-in", "listen": "127.0.0.1", "listen_port": 2080 }
```
