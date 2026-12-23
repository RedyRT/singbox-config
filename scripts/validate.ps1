param(
    [string]$SingBoxPath
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$templateDir = Join-Path $root 'references/templates'
$targetVersion = '1.14.11'
$realPath = Join-Path $templateDir "config-$targetVersion-tun-realip.json"
$fakePath = Join-Path $templateDir "config-$targetVersion-tun-fakeip.json"
$defaultPath = Join-Path $root 'references/template.json'

function Assert-Valid($condition, [string]$message) {
    if (-not $condition) { throw $message }
}

# These checks describe the bundled templates, not every valid sing-box profile.
function Get-UniqueTags($items, $kind) {
    $tags = @($items | ForEach-Object { $_.tag })
    Assert-Valid ($tags.Count -gt 0 -and $tags -cnotcontains '' -and $tags -notcontains $null) "Missing $kind tag in $path"
    Assert-Valid (@($tags | Select-Object -Unique).Count -eq $tags.Count) "Duplicate $kind tags in $path"
    $tags
}

function Test-RuleReferences($rules, [bool]$isDNS) {
    foreach ($rule in $rules) {
        foreach ($tag in $rule.rule_set) {
            Assert-Valid ($tag -cin $ruleSetTags) "Unknown rule-set $tag in $path"
        }
        if ($rule.outbound) { Assert-Valid ($rule.outbound -cin $outboundTags) "Unknown route outbound in $path" }
        if ($rule.server) { Assert-Valid ($rule.server -cin $dnsTags) "Unknown DNS server in $path" }
        if ($isDNS) {
            Assert-Valid (-not $rule.PSObject.Properties['strategy']) "Deprecated DNS rule-action strategy in $path"
            if ($rule.ip_cidr -or $rule.ip_is_private -or $rule.ip_accept_any) {
                Assert-Valid ($rule.match_response) "DNS address filter needs match_response in $path"
            }
        }
        if ($rule.rules) { Test-RuleReferences $rule.rules $isDNS }
    }
}

function Test-AdPriority($rules, $blockedRule) {
    $ads = @($rules | Where-Object { $_.rule_set -ccontains 'geosite-ads' -and $_.action -ceq 'reject' })
    Assert-Valid ($ads.Count -eq 1 -and [array]::IndexOf($rules, $ads[0]) -lt [array]::IndexOf($rules, $blockedRule)) "Ad rejection must precede blocked domains in $path"
}

$files = @(Get-ChildItem $templateDir -Filter '*.json')
Assert-Valid ($files.Count -eq 2) 'Expected exactly two versioned templates.'
Assert-Valid (Test-Path $realPath) 'Missing RealIP template.'
Assert-Valid (Test-Path $fakePath) 'Missing FakeIP template.'
Assert-Valid ((Get-FileHash $defaultPath).Hash -eq (Get-FileHash $realPath).Hash) 'Default template must be identical to RealIP.'

$paths = @($defaultPath, $realPath, $fakePath)
foreach ($path in $paths) {
    $raw = Get-Content -Raw $path
    $c = $raw | ConvertFrom-Json
    Assert-Valid ($c.route.final -ceq 'direct' -and $c.dns.final -ceq 'local-dns') "Russia selective defaults must fall back to direct traffic and local DNS in $path"
    $api = $c.experimental.clash_api
    Assert-Valid ($api.default_mode -ceq 'Rule' -and $api.external_controller -ceq '127.0.0.1:9091') "Expected loopback API in Rule mode in $path"
    $outboundTags = @(Get-UniqueTags $c.outbounds 'outbound')
    $dnsTags = @(Get-UniqueTags $c.dns.servers 'DNS')
    $ruleSetTags = @(Get-UniqueTags $c.route.rule_set 'rule-set')
    $httpTags = @(Get-UniqueTags $c.http_clients 'HTTP client')
    Assert-Valid ($raw -notmatch 'alidns|223\.5\.5\.5|geosite-cn|geoip-cn|geolocation-!cn|jsdelivr') "Obsolete regional defaults in $path"
    $blockedRoute = @($c.route.rules | Where-Object { $_.rule_set -ccontains 'geosite-ru-blocked' })
    Assert-Valid ($blockedRoute.Count -eq 1 -and $blockedRoute[0].action -ceq 'route' -and $blockedRoute[0].outbound -ceq 'blocked-services') "Missing selective blocked-domain route in $path"
    Test-AdPriority $c.route.rules $blockedRoute[0]
    $blockedSelector = @($c.outbounds | Where-Object tag -ceq 'blocked-services')
    Assert-Valid ($blockedSelector.Count -eq 1 -and $blockedSelector[0].type -ceq 'selector' -and $blockedSelector[0].default -ceq 'proxy' -and $blockedSelector[0].outbounds -ccontains 'direct') "Missing blocked-services selector in $path"
    $node = $c.outbounds | Where-Object tag -CEQ 'your-node-tag'
    $direct = $c.outbounds | Where-Object tag -CEQ 'direct'
    Assert-Valid ($node.type -ceq 'vless' -and $direct.type -ceq 'direct') "Unexpected node or direct outbound in $path"
    $proxy = $c.outbounds | Where-Object tag -CEQ 'proxy'
    $auto = $c.outbounds | Where-Object tag -CEQ 'auto'
    Assert-Valid ($proxy.type -ceq 'selector' -and $auto.type -ceq 'urltest') "Missing proxy or auto in $path"
    foreach ($group in @($proxy, $auto)) {
        Assert-Valid ($group.outbounds -ccontains 'your-node-tag') "Missing node in $($group.tag) in $path"
        foreach ($member in $group.outbounds) {
            Assert-Valid ($member -ceq 'your-node-tag' -or ($group.tag -ceq 'proxy' -and $member -ceq 'auto')) "Unprotected or cyclic proxy member $member in $path"
        }
    }
    $blockedDNS = @($c.dns.rules | Where-Object { $_.rule_set -ccontains 'geosite-ru-blocked' })
    $realDNS = @($blockedDNS | Where-Object server -CEQ 'remote-dns')
    $expectedBlocked = if ($path -eq $fakePath) { 2 } else { 1 }
    Assert-Valid ($blockedDNS.Count -eq $expectedBlocked -and $realDNS.Count -eq 1 -and $realDNS[0].action -ceq 'route' -and -not $realDNS[0].query_type) "Blocked domains need remote real DNS in $path"
    Test-AdPriority $c.dns.rules $blockedDNS[0]
    $remote = $c.dns.servers | Where-Object tag -CEQ 'remote-dns'
    $local = $c.dns.servers | Where-Object tag -CEQ 'local-dns'
    Assert-Valid ($remote.type -ceq 'https' -and $remote.detour -ceq 'proxy' -and $remote.server -and $local.type -ceq 'local') "Expected proxied DoH and local DNS in $path"
    $downloadClient = @($c.http_clients | Where-Object tag -CEQ $c.route.default_http_client)
    Assert-Valid ($downloadClient.Count -eq 1 -and $downloadClient[0].detour -ceq 'proxy') "Rule-set downloads must use the proxy in $path"
    foreach ($set in $c.route.rule_set) {
        Assert-Valid ($set.type -ceq 'remote' -and $set.url -cmatch '^https://') "Expected remote HTTPS rule-set in $path"
        if ($set.PSObject.Properties['http_client']) {
            Assert-Valid ($set.http_client -ceq $c.route.default_http_client) "Unexpected rule-set download override in $path"
        }
    }
    Assert-Valid ($c.route.default_domain_resolver -ceq 'local-dns') "Proxy bootstrap must be independent of proxied DNS in $path"
    Assert-Valid ($raw -notmatch '"protocol"\s*:\s*"stun"|"port"\s*:\s*853') "Selective defaults must not globally block STUN or DoT in $path"
    Assert-Valid ($raw -notmatch '"(independent_cache|store_rdrc|rdrc_timeout|download_detour|rule_set_ip_cidr_accept_empty|acme)"\s*:') "Deprecated or removed field in $path"
    Assert-Valid (-not $c.services -and $raw -notmatch '"type"\s*:\s*"(?:ccm|ocm)"') "Removed or unexpected top-level service in $path"
    Assert-Valid ($c.dns.strategy -ceq 'ipv4_only') "Expected IPv4-only lookup strategy in $path"
    $cache = $c.experimental.cache_file
    Assert-Valid ($c.dns.optimistic -eq $true -and $cache.enabled -eq $true -and $cache.store_dns -eq $true -and $c.dns.reverse_mapping -eq $true) "Missing DNS caching or reverse mapping in $path"
    $first = $c.dns.rules[0]
    Assert-Valid (($first.query_type -join ',') -ceq 'AAAA' -and $first.action -ceq 'predefined' -and $first.rcode -ceq 'NOERROR' -and -not $first.answer) "Missing empty AAAA response in $path"
    $hostsRule = $c.dns.rules[1]
    Assert-Valid ($hostsRule.preferred_by -ceq 'hosts' -and $hostsRule.server -ceq 'hosts') "Missing hosts-aware matching in $path"
    $tun = @($c.inbounds | Where-Object type -ceq 'tun')
    Assert-Valid ($tun.Count -eq 1 -and $tun[0].dns_mode -ceq 'hijack' -and $tun[0].auto_route -eq $true) "Invalid TUN DNS mode in $path"
    Assert-Valid (($tun[0].address -join ',') -ceq '172.19.0.1/30' -and $tun[0].stack -ceq 'mixed' -and $tun[0].strict_route -eq $true) "Expected IPv4-only mixed TUN in $path"
    Assert-Valid ($c.route.rules[0].action -ceq 'sniff') "Sniff must be the first route rule in $path"
    $hijack = $c.route.rules[1]
    Assert-Valid ($hijack.type -ceq 'logical' -and $hijack.rules.Count -eq 2 -and $hijack.action -ceq 'hijack-dns' -and $hijack.mode -ceq 'or' -and $hijack.rules[0].protocol -ceq 'dns' -and $hijack.rules[1].port -eq 53) "Invalid DNS hijack rule in $path"
    Assert-Valid ($c.route.auto_detect_interface -eq $true) "Missing interface detection in $path"
    Test-RuleReferences $c.route.rules $false
    Test-RuleReferences $c.dns.rules $true
    foreach ($outbound in $c.outbounds) {
        foreach ($member in @($outbound.outbounds)) {
            if ($member) { Assert-Valid ($member -cin $outboundTags) "Unknown selector/URLTest member $member in $path" }
        }
        if ($outbound.default) { Assert-Valid ($outbound.default -cin $outbound.outbounds) "Invalid selector default in $path" }
    }
    Assert-Valid ($c.route.default_http_client -is [string]) "Default HTTP client must be a tag in $path"
    Assert-Valid ($c.route.final -cin $outboundTags -and $c.dns.final -cin $dnsTags) "Invalid final target in $path"
    Assert-Valid ($c.route.default_http_client -cin $httpTags) "Missing explicit HTTP client in $path"
    Assert-Valid ($c.route.default_domain_resolver -cin $dnsTags) "Unknown bootstrap resolver in $path"
    foreach ($client in $c.http_clients) {
        Assert-Valid ($client.detour -cin $outboundTags) "Unknown HTTP client detour in $path"
    }
    $fakeServers = @($c.dns.servers | Where-Object type -ceq 'fakeip')
    if ($path -eq $fakePath) {
        Assert-Valid ($fakeServers.Count -eq 1 -and $fakeServers[0].tag -ceq 'fakeip-dns' -and $cache.store_fakeip -eq $true) 'FakeIP needs a server and persistent mappings.'
        $fakeRule = @($c.dns.rules | Where-Object server -ceq 'fakeip-dns')
        Assert-Valid ($fakeRule.Count -eq 1 -and $fakeRule[0].action -ceq 'route' -and ($fakeRule[0].query_type -join ',') -ceq 'A,AAAA') 'Expected FakeIP for address queries only.'
        Assert-Valid (($fakeRule[0].rule_set -join ',') -ceq 'geosite-ru-blocked' -and -not $fakeRule[0].invert) 'FakeIP must only apply to selected blocked domains.'
        Assert-Valid ([array]::IndexOf($c.dns.rules, $fakeRule[0]) -lt [array]::IndexOf($c.dns.rules, $realDNS[0])) 'Selective FakeIP must precede real DNS for blocked domains.'
    } else {
        Assert-Valid ($fakeServers.Count -eq 0 -and -not $cache.store_fakeip) 'RealIP variant has invalid mapping settings.'
    }
    Write-Output "PASS structure: $([IO.Path]::GetFileName($path))"
}

$documents = @(Get-Item (Join-Path $root 'SKILL.md')) + @(Get-ChildItem $root -Filter 'README*.md') + @(Get-ChildItem (Join-Path $root 'references') -Filter '*.md')
foreach ($document in $documents) {
    $text = Get-Content -Raw $document.FullName
    if ($document.Name -ceq 'SKILL.md' -or $document.Name -like 'README*.md') {
        Assert-Valid ($text.Contains("/releases/tag/v$targetVersion")) "Missing target release in $($document.Name)"
    }
    foreach ($match in [regex]::Matches($text, '(?m)^(?:# |description: )[^\r\n]*?\b(\d+\.\d+\.\d+)\b|github\.com/SagerNet/sing-box/(?:tree|blob|releases/tag)/v(\d+\.\d+\.\d+)')) {
        $reference = $match.Groups[1].Value + $match.Groups[2].Value
        Assert-Valid ($reference -eq $targetVersion) "Stale target $reference in $($document.Name)"
    }
    foreach ($match in [regex]::Matches($text, 'config-[0-9.]+-tun(?:-realip|-fakeip)?\.json')) {
        Assert-Valid (Test-Path (Join-Path $templateDir $match.Value)) "Broken template reference $($match.Value)"
    }
}
Write-Output 'PASS documentation version and template references'

if (-not $SingBoxPath) {
    Write-Output "Binary checks skipped; supply -SingBoxPath to validate with sing-box $targetVersion."
    exit 0
}

$binary = (Get-Command $SingBoxPath -ErrorAction Stop).Source
$version = & $binary version
$versionPattern = '(?m)^sing-box version ' + [regex]::Escape($targetVersion) + '\s*$'
Assert-Valid ($LASTEXITCODE -eq 0 -and ($version -join "`n") -match $versionPattern) "Validation requires the sing-box $targetVersion binary."
$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ('sing-box-skill-check-' + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory $tempRoot
try {
    foreach ($path in $paths) {
        $c = Get-Content -Raw $path | ConvertFrom-Json
        # Keep VLESS/Reality and all routing fields; replace only invalid credential placeholders.
        $node = $c.outbounds | Where-Object tag -ceq 'your-node-tag'
        $node.uuid = '00000000-0000-4000-8000-000000000001'
        $node.tls.reality.public_key = 'jNXHt1yRo0vDuchQlIP6Z0ZvjT3KtzVI-T4E7RoLJS0'
        $node.tls.reality.short_id = '0123456789abcdef'
        $tempFile = Join-Path $tempRoot ([IO.Path]::GetFileName($path))
        [IO.File]::WriteAllText($tempFile, ($c | ConvertTo-Json -Depth 100), (New-Object Text.UTF8Encoding $false))
        & $binary check -c $tempFile -D $tempRoot
        Assert-Valid ($LASTEXITCODE -eq 0) "sing-box check failed for $path"
        Write-Output "PASS sing-box $targetVersion check: $([IO.Path]::GetFileName($path))"
    }
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force
}
