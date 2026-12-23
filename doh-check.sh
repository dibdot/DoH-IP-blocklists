#!/bin/sh
# doh-check - probe the IPv4 addresses in doh-ipv4.txt for a working DoH service
# and report the hit rate plus failure reasons, the lists remain untouched
# Copyright (c) 2026 Dirk Brenken (dev@brenken.org)
#
# This is free software, licensed under the GNU General Public License v3.

# disable (s)hellcheck in release
# shellcheck disable=all

# prepare environment
#
export LC_ALL=C
input="./doh-ipv4.txt"
result="./doh-check.txt"
paths="/dns-query / /doh"
jobs="100"

# DNS wire format query (example.com, type A, ID 0), base64url encoded
#
query="AAABAAABAAAAAAAAB2V4YW1wbGUDY29tAAABAAE"

# probe mode, check a single IP/domain pair and print 'ip domain state detail'
#
if [ "${1}" = "probe" ]; then
	ip="${2}"
	domain="${3}"
	state=""
	for path in ${paths}; do
		out="$(curl -s -o /dev/null --noproxy '*' --connect-timeout 3 --max-time 5 \
			--resolve "${domain}:443:${ip}" -H "accept: application/dns-message" \
			-w '%{http_code} %{size_download} %{content_type}' "https://${domain}${path}?dns=${query}" 2>/dev/null)"
		rc="${?}"
		code="${out%% *}"
		out="${out#* }"
		size="${out%% *}"
		type="${out#* }"
		case "${rc}" in
		0)
			case "${code} ${type}" in
			"200 application/dns-message"*)
				if [ "${size%%.*}" -ge 12 ]; then
					printf "%s %s %s %s\n" "${ip}" "${domain}" "confirmed" "${path}"
					exit 0
				fi
				reason="http-200-empty"
				;;
			"200 "*)
				reason="http-200-no-dns"
				;;
			*)
				reason="http-${code}"
				;;
			esac
			;;
		7)
			reason="connect-failed"
			;;
		28)
			reason="timeout"
			;;
		60)
			reason="certificate"
			;;
		*)
			reason="curl-${rc}"
			;;
		esac
		[ -z "${state}" ] && state="${reason}"

		# no HTTP response at all, other paths are pointless
		#
		[ "${rc}" != "0" ] && break
	done
	printf "%s %s %s %s\n" "${ip}" "${domain}" "failed" "${state}"
	exit 0
fi

# sanity pre-checks
#
for tool in curl awk sort xargs; do
	if ! command -v "${tool}" >/dev/null 2>&1; then
		printf "%s\n" "ERR: ${tool} not found"
		exit 1
	fi
done
if [ ! -s "${input}" ]; then
	printf "%s\n" "ERR: ${input} not found or empty"
	exit 1
fi

# probe all IP/domain pairs
#
start="$(date "+%s")"
awk '{ip=$1;sub(/^[^#]*#[ \t]*/,"");n=split($0,dom,/,[ \t]*/);for(i=1;i<=n;i++)if(dom[i]!="")print ip,dom[i]}' "${input}" |
	xargs -P "${jobs}" -n 2 sh "${0}" probe | sort -t. -k1,1n -k2,2n -k3,3n -k4,4n >"${result}"
duration="$(($(date "+%s") - start))"

# final report
#
awk -v duration="${duration}" '
function pct(x, y) { return y ? sprintf("%.1f%%", x * 100 / y) : "-" }
{
	pairs++; ip[$1]; dom[$2]
	if ($3 == "confirmed") { ok++; ip_ok[$1]; dom_ok[$2]; path[$4]++ }
	else reason[$4]++
}
END {
	for (i in ip) ips++
	for (i in ip_ok) ips_ok++
	for (i in dom) doms++
	for (i in dom_ok) doms_ok++
	printf "::: Duration: %dm %ds\n", duration / 60, duration % 60
	printf "::: Confirmed IPs:     %d/%d (%s)\n", ips_ok, ips, pct(ips_ok, ips)
	printf "::: Confirmed domains: %d/%d (%s)\n", doms_ok, doms, pct(doms_ok, doms)
	printf "::: Confirmed pairs:   %d/%d (%s)\n", ok, pairs, pct(ok, pairs)
	print "::: Confirmed pairs by path"
	for (i in path) printf "%6d  %s\n", path[i], i | "sort -rn"
	close("sort -rn")
	print "::: Failed pairs by reason"
	for (i in reason) printf "%6d  %s\n", reason[i], i | "sort -rn"
	close("sort -rn")
}' "${result}"
