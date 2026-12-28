# DoH-IP-blocklists

This repo contains the domain names and the IPv4/IPv6 addresses of public DNS-over-HTTPS (DoH) servers, plus the addresses of public DNSCrypt resolvers on port 443. The lists are used e.g. by the OpenWrt packages [banIP](https://github.com/openwrt/packages/tree/master/net/banip) (IP lists) and [adblock](https://github.com/openwrt/packages/tree/master/net/adblock) (domain list).

## Source lists
These two files are maintained manually and updated on a regular basis:
* `doh-domains_overall.txt`: all known DoH domains, active and abandoned
* `dnscrypt-resolvers.txt`: public DNSCrypt resolvers on port 443, extracted from the [public DNSCrypt list](https://github.com/DNSCrypt/dnscrypt-resolvers)

## Generated lists
All other lists are generated from the source lists by the script `doh-lookup.sh`. It runs every hour via GitHub Actions and commits the lists if anything has changed. Each of them is available as `.txt` and `.json`:

| List                    | Content                                                                                           |
| :---------------------- | :------------------------------------------------------------------------------------------------ |
| `doh-domains`           | active domains, i.e. domains which currently resolve to at least one public IP address            |
| `doh-domains_abandoned` | domains which currently don't resolve, they are checked again with every run                      |
| `doh-ipv4`              | IPv4 addresses of all active domains and DNSCrypt resolvers                                       |
| `doh-ipv6`              | IPv6 addresses of all active domains and DNSCrypt resolvers                                       |
| `doh-ipv4_confirmed`    | subset of `doh-ipv4`, addresses which answered a real DoH request or a DNSCrypt certificate query |
| `doh-ipv6_confirmed`    | subset of `doh-ipv6`, addresses of the domains and DNSCrypt resolvers confirmed via IPv4          |

The IP lists in `.txt` format contain one address per line, followed by the related domains as a comment. DNSCrypt resolvers are marked with `dnscrypt:<name>`. The `.json` files are plain arrays without comments:
```
9.9.9.9             # dns.quad9.net, dns9.quad9.net
23.133.64.121       # dnscrypt:dnscry.pt-calgary, yyc01.dnscry.pt
```

## Which list should I use?
* **DNS based blocking:** use `doh-domains_overall.txt`. A blocked domain doesn't affect other services and returning servers are already covered.
* **IP based blocking with few false positives:** use the `_confirmed` lists.
* **IP based blocking with maximum coverage:** use `doh-ipv4` and `doh-ipv6`. They may contain addresses which no longer provide DoH, e.g. if a domain has been moved to a shared web hoster.

Even confirmed addresses may be shared with other services, e.g. behind a CDN. It's therefore recommended to limit IP based blocking to the relevant ports, usually 443 (tcp and udp).

## Good to know
* A DoH address is confirmed if it answers a request on the default path `/dns-query` with a valid certificate. Servers which use a different path, require authentication or block the GitHub runners are missing in the `_confirmed` lists.
* A confirmed address remains in the list as long as it's still part of the regular list, it will not be probed again.
* IPv6 addresses are not probed separately, servers without a confirmed IPv4 address are therefore missing in `doh-ipv6_confirmed`.
* The iCloud Private Relay hosts (`mask.icloud.com`, `mask-h2.icloud.com`, `mask-api.icloud.com`) are only part of the domain lists, because their addresses are shared with other Apple services. Block them via DNS.

Have fun!  
Dirk Brenken
