# December 2026 IP/SNI Measurements: Evidence and Limits

Reviewed 2026-12-11. This is a self-contained paraphrase and data audit, not a copy of the articles or a list of working proxy servers. Use [Russia DPI diagnostics](russia-dpi.md) for the operational strategy and [node conversion](node-conversion.md) for supported VLESS transports.

## Provenance

- Secondary report: Alexander Antipov, SecurityLab, December 9, 2026, “VPN больше не спрятаться за Google. В России обнаружили признаки нового механизма блокировок”, news item 585294. [Report](https://www.securitylab.ru/news/585294.php).
- Primary report: redlinedeveloper / Red Atlas, December 8, 2026, “Hetzner открыт, но молчит на SNI google.com: замер из России”, Habr article 1117596. Attribution is plain text; opening that page is not required.
- [Published data and scripts](https://redline.ac/media/habr/sni0812/sni0812_data.zip), archive root `sni0812/`. Retrieved archive SHA-256: `2a2050b4b3ba021292c5c77ec52f4b86b717c6306811ab3d6c0e25d474047576`. This identifies the inspected download, not a publisher signature or proof that the measurements are authentic.

The counts below were recalculated from the supplied JSONL/CSV files or checked against the supplied aggregates. This is an independent analysis of one author's dataset, **not an independent repetition of the network experiment**. No mass probes or third-party scanning scripts are needed to use this skill. The source pages and archive are optional audit references; the relevant conclusions and caveats are preserved here.

## What the Probes Actually Measure

`snimatrix.py` connects to TCP 443, sends a synthetic ClientHello, and reads up to five bytes. Its result codes mean:

| Code | Meaning in the script | What it does not establish |
|------|-----------------------|----------------------------|
| `P` | Some response bytes arrived | A completed TLS handshake, certificate validity, VLESS authentication, or sustained usable traffic. TLS alerts can also produce bytes. |
| `S` | TCP connected, but the read timed out | DPI by itself; rate limits, path loss, and server behavior can look the same. |
| `C` | Read returned EOF | Successful TLS, or the same failure as a silent timeout. |
| `R` | Connection reset exception | A silent drop, or who generated the reset. |
| `N` | TCP connection attempt raised an exception or timed out | Packet-capture proof that a SYN was dropped. `probe2.py` also groups timeout and OS errors here. |
| `E` | Other error | A diagnosed censorship mechanism. |

The configurable SNI is the intended experimental variable. The script also regenerates random fields/key-share bytes and adjusts padding; packets are not literally identical byte-for-byte except for SNI. It does not complete TLS, reproduce a browser fingerprint, or authenticate a proxy. The author's description calls the probe a 517-byte ClientHello; byte size is not a detection threshold or a recommended client setting.

The SNI matrices used three workers, one-second gaps per worker, randomized task order, one attempt per endpoint/name per vantage, and an SSH control probe every 40 tests. These are experimental parameters, not discovered safe limits. The wider matrix covers **eight IPs**, not 6.3 million IP/SNI combinations.

## Reconciled Results

| Finding | Dataset support and interpretation |
|---------|------------------------------------|
| Broad December 6 inventory | `raw/fp_hosters.csv`: 158 providers, 6,072,549 EU-responsive addresses plus 219,187 others = 6,291,736 total; `raw/fp_nets.csv`: 60,497 /24 rows. These are hosting addresses, not identified VPN/VLESS servers. |
| Direct-IP classification | 96,559 addresses classified `ipblock`, 1.59% of the EU-responsive total. This is a sample/path classification, not a national blocklist or proof of a particular censor. Do not mix in `cut`, `flaky`, or every failed application probe. |
| Distribution within /24 | Among 57,386 /24s with at least five EU-responsive addresses, 21,995 contain `ipblock` addresses; only 17 have every observed live address in that category (669 addresses). 90.6% of classified blocked addresses **within that qualifying subset** lie in /24s with less than 25% classified blocked. This supports predominantly address-specific restriction in that sample, not impossibility of subnet filtering. |
| Initial SNI matrix | 48 IPs across eight providers, 16 SNI variants, two RU vantages: 1,536 target probes. On the sampled Hetzner, DigitalOcean, OVH, and Vultr endpoints, several popular-site names produced no response while comparison names/no SNI produced responses. The tested Contabo/Selectel endpoints did not show that same pattern. This is not a hosting-provider recommendation. |
| Wide SNI matrix | Eight IPs (four Hetzner, four DigitalOcean), 65 variants, two RU vantages = 1,040 target probes. 24 names returned `P` in all 16 probes; 36 returned `S` in all 16; two more (`twitter.com`, `bbc.com`) had 15 `S` and one `R` each. Three (`ya.ru`, `icloud.com`, `yahoo.com`) had eight `P` and eight `S`, split by provider. Thus the reported **38 non-answering names are not 38 all-timeout names**. |
| European SNI control | The two EU matrix files contain 1,288 target probes: 1,275 `P`, 13 `C`, zero `S`. This supports a vantage/path-dependent difference; it does not identify the responsible equipment or operator. Control probes are excluded from these totals. |
| RU control probes | The initial matrices contain 38/38 successful SSH canaries; the wide matrices contain 26/26. A healthy canary helps detect a broken measurement source, but cannot eliminate every destination-specific rate limit or routing difference. |
| Two-day repeat | For 2,819 previously `ipblock` observations with an EU response and available RU retest: 1,731 no TCP (61.4%), 830 response bytes (29.4%), 247 post-connect silence (8.8%), 11 mixed (0.4%). Another 194 lacked the qualifying EU response and are excluded. For 3,768 previously open observations, 55 became no-TCP (1.5%); 102 lacking the EU response are excluded. These two snapshots do not establish a recovery schedule; “response bytes” is weaker than restored VPN service. |
| Home/DC comparison | `raw/atlas_home_vs_dc.txt`: 208/227 agreement (91.6%); 15 home-only restrictions and four DC-only restrictions. The selection favors disputed addresses. It is not representative national prevalence and does not establish a rigorous nationwide lower bound. |

The reported repeat provider rates can be reproduced from `raw/t2_A_by_hoster.csv` using `(ssh_noTCP + nosni_noTCP) / (ssh_n + nosni_n)`, as in `chart_rank.py`. They are pooled EU-qualified SSH/no-SNI observations, not the wide SNI matrix or a random sample of all consumer VPN users:

| Provider | No-TCP rate in that repeat sample |
|----------|----------------------------------|
| Hetzner | 0.8% |
| DigitalOcean | 0.6% |
| OVH | 1.1% |
| Vultr / Contabo | 0.2% each |
| 4VPS | 12.1% |
| Xorek | 12.0% |
| Servhost | 11.4% |
| Veesp | 10.1% |
| Gcore | 9.7% |

These rates neither support the rumor “70% of Hetzner is IP-blocked” nor guarantee that any new address or TLS name will work. Do not turn rankings into automated country/ASN routing or a purchase recommendation.

## Confounders and Claims Not Established

- The December 6 inventory used Selectel and LandVPS RU points; the main repeat/SNI investigation used LandVPS vantages. The main RU points are data-center paths, not a representative sample of residential/mobile networks. The second RU repeat file has only 7,150 rows versus 30,734 in the first; the aggregation uses available observations, so not every result has two independent RU confirmations.
- `analyze_t2.py` compares the repeat RU files with the supplied `t1_` EU files. Do not describe every repeat as a synchronized four-vantage experiment or treat correlated points from one provider as independent operators.
- Long/high-load scans produced extensive post-TCP silence, including from European points; idle retests recovered. The author discarded `raw/run1_conc300_invalid`. Do not reuse its percentages, infer DPI from scan silence alone, or infer a universal three-handshake threshold. The fingerprint experiment was not published as usable evidence.
- “Google SNI failed on an unrelated hosting IP” does **not** mean ordinary access to Google's own infrastructure was blocked. Some names sharing a service/brand behaved differently. The complete historical domain list is intentionally not a client preset.
- The evidence is consistent with filtering involving destination IP/path and visible SNI. It does not establish a newly deployed nationwide mechanism, RKN attribution, intention to detect VPNs, TLS decryption, a ban on VLESS, or the failure of every Reality profile.
- Native plain ClientHello SNI is normally visible without decrypting application traffic. DoH protects DNS transport, not that subsequent ClientHello. ECH requires actual client/server support and protects the inner name, not the destination IP or every outer-handshake property.
- Separate news about new-IP lifetimes of minutes and an MTS incident are contextual reports, not results measured by this dataset. They are not promoted to confirmed mechanisms or new presets here.

## Operational Consequence

Treat availability as **network + time + destination IP/port + outer TLS profile + authenticated application traffic**, not just a green ping or TCP test. First localize the failure stage; then trial an operator-supported change on the affected network. Keep the existing selective routing policy unless the user requests another policy. Neither gRPC/WS, ECH, fragmentation, self-hosted SNI, nor a different exit is proven by this study to bypass the observed filtering.
