# DoH-IP-blocklists

This repo contains the domain names and the IPv4/IPv6 addresses of public DoH server and of public DNSCrypt resolvers on port 443.  
The main domain list `doh-domains_overall.txt` and the DNSCrypt resolver list `dnscrypt-resolvers.txt` are manually updated on a regular basis (usually once a month). The latter is extracted from the [public DNSCrypt list](https://github.com/DNSCrypt/dnscrypt-resolvers) with the help of the script `dnscrypt-update.sh`, its entries are marked with `dnscrypt:<name>` in the ip lists. All other output files in this repo are derived from these files and generated automatically with the help of the script `doh-lookup.sh`:  
  * `doh-domains[.txt|.json]`: active or accessible domains  
  * `doh-domains_abandoned[.txt|.json]`: unavailable domains  
  * `doh-ipv4[.txt|.json]`: list with the ipv4 addresses of the accessible domains  
  * `doh-ipv6[.txt|.json]`: list with the ipv6 addresses of the accessible domains  
  * `doh-ipv4_confirmed[.txt|.json]`: subset of the ipv4 list, addresses which answered a real DoH request on `/dns-query` or a DNSCrypt certificate query  
  * `doh-ipv6_confirmed[.txt|.json]`: subset of the ipv6 list, addresses of the domains/DNSCrypt resolvers confirmed via ipv4 (not probed separately)  

The doh-lookup script runs automatically every hour via GitHub actions and updates the above listed output files within the repo if anything has changed.  

Have fun!  
Dirk Brenken  
