#!/bin/sh
# doh-lookup - retrieve IPv4/IPv6 addresses via dig from a given domain list
# and write the adjusted output to separate lists (IPv4/IPv6 addresses plus domains)
# Copyright (c) 2019-2026 Dirk Brenken (dev@brenken.org)
#
# This is free software, licensed under the GNU General Public License v3.

# disable (s)hellcheck in release
# shellcheck disable=all

# prepare environment
#
export LC_ALL=C
export PATH="/usr/sbin:/usr/bin:/sbin:/bin"
input="./doh-domains_overall.txt"
input_dnscrypt="./dnscrypt-resolvers.txt"
check_domains="google.com heise.de openwrt.org"
cache_domains="doh.dns.apple.com doh.dns.apple.com.v.aaplimg.com dns.nextdns.io dns.cloudflare.com"
noip_domains="mask-api.icloud.com mask-h2.icloud.com mask.icloud.com"
ecs_domains="alidns.com aaplimg.com apple.com nextdns.io openbld.net"
ecs_views="8.8.8.8,73.0.0.0/24 8.8.8.8,79.192.0.0/24 8.8.8.8,95.24.0.0/24 8.8.8.8,49.36.0.0/24 8.8.8.8,123.112.0.0/24 8.8.8.8,126.0.0.0/24 8.8.8.8,1.120.0.0/24"
static_ips="
dnsforge.de,176.9.1.117,176.9.93.198,2a01:4f8:141:316d::117,2a01:4f8:151:34aa::198
doh.ffmuc.net,5.1.66.255,2001:678:e68:f000::
pidoh.mapledns.net,109.94.171.235,188.245.192.196,2a01:4f8:c17:ce2d::1,2a03:d9c2:100:12cd::a
dns.moklav.co.jp,144.79.161.89,2402:4160:100::54
doh.safesurfer.io,2600:1901:0:5a82::
dns.safesurfer.co.nz,2603:1030:7:7::3b
freedns.controld.com,76.76.2.0,76.76.10.0,2606:1a40::,2606:1a40::1,2606:1a40::2,2606:1a40::3,2606:1a40::4,2606:1a40::5
freedns.controld.com,2606:1a40:1::,2606:1a40:1::1,2606:1a40:1::2,2606:1a40:1::3,2606:1a40:1::4,2606:1a40:1::5
security-filter-dns.cleanbrowsing.org,185.228.169.9
"
doh_query="/dns-query?dns=AAABAAABAAAAAAAAB2V4YW1wbGUDY29tAAABAAE"
dig_tool="$(command -v dig)"
awk_tool="$(command -v awk)"
srt_tool="$(command -v sort)"
cat_tool="$(command -v cat)"
nc_tool="$(command -v nc)"
curl_tool="$(command -v curl)"
: >"./ipv4.tmp"
: >"./ipv6.tmp"
: >"./ipv4_ecs.tmp"
: >"./ipv6_ecs.tmp"
: >"./ipv4_cache.tmp"
: >"./ipv6_cache.tmp"
: >"./domains.tmp"
: >"./domains_abandoned.tmp"
: >"./probe.tmp"
: >"./confirmed.tmp"
[ -f "./doh-ipv4.txt" ] || : >"./doh-ipv4.txt"
[ -f "./doh-ipv6.txt" ] || : >"./doh-ipv6.txt"
[ -f "./doh-ipv4_confirmed.txt" ] || : >"./doh-ipv4_confirmed.txt"

# sanity pre-checks
#
if [ ! -x "${dig_tool}" ] || [ ! -x "${awk_tool}" ] || [ ! -x "${srt_tool}" ] || [ ! -x "${cat_tool}" ] || [ ! -x "${nc_tool}" ] || [ ! -x "${curl_tool}" ] || [ ! -s "${input}" ]; then
	printf "%s\n" "ERR: base pre-processing check failed"
	exit 1
fi

for domain in ${check_domains}; do
	out="$("${dig_tool}" +noall +answer +time=2 +tries=3 "${domain}" A "${domain}" AAAA 2>/dev/null)"
	if [ -z "${out}" ]; then
		printf "%s\n" "ERR: domain pre-processing check failed"
		exit 1
	else
		ips="$(printf "%s" "${out}" | "${awk_tool}" '{printf "%s ",$NF}')"
		if [ -z "${ips}" ]; then
			printf "%s\n" "ERR: ip pre-processing check failed"
			exit 1
		fi
	fi
done

# ECS pre-check, keep only views where the resolver really forwards the client subnet
#
ecs_ok=""
for view in ${ecs_views}; do
	out="$("${dig_tool}" +short +time=2 +tries=3 +subnet="${view#*,}" @"${view%%,*}" o-o.myaddr.l.google.com TXT 2>/dev/null)"
	case "${out}" in
	*"edns0-client-subnet ${view#*,}"*)
		ecs_ok="${ecs_ok} ${view}"
		;;
	*)
		printf "%s\n" "::: ECS view ${view} not usable, skipped (response: $(printf "%s" "${out:-none}" | tr '\n' ' '))"
		;;
	esac
done
printf "%s\n" "::: Active ECS views:${ecs_ok:- none}"

# pre-fill cache domains (only reachable IPs or fallback to raw cache entries)
#
printf "%s\n" "::: Start cache pre-filling"
cnt="0"
for domain in ${cache_domains}; do

	# IPv4 cache check
	#
	: >"./ipv4_cache_${domain}.tmp"
	"${awk_tool}" -v dom="${domain}" '$0~dom{print $1}' "./doh-ipv4.txt" >"./cache_ips.tmp"
	while read -r ip; do
		[ -z "${ip}" ] && continue
		(
			if "${nc_tool}" -4 -w 3 -z "${ip}" 443 >/dev/null 2>&1; then
				printf "%-20s# %s\n" "${ip}" "${domain}" >>"./ipv4_cache_${domain}.tmp"
			fi
		) &
		cnt="$((cnt + 1))"
		hold="$((cnt % 50))"
		[ "${hold}" = "0" ] && wait
	done <"./cache_ips.tmp"
	wait
	if [ ! -s "./ipv4_cache_${domain}.tmp" ]; then
		printf "%s\n" "::: IPv4: no reachable IPs for ${domain} in cache, fallback to raw cache entries"
		"${awk_tool}" -v dom="${domain}" '$0~dom{print $1}' "./doh-ipv4.txt" |
			while read -r ip; do
				[ -z "${ip}" ] && continue
				printf "%-20s# %s\n" "${ip}" "${domain}" >>"./ipv4_cache_${domain}.tmp"
			done
	fi

	# IPv6 cache check
	#
	: >"./ipv6_cache_${domain}.tmp"
	"${awk_tool}" -v dom="${domain}" '$0~dom{print $1}' "./doh-ipv6.txt" >"./cache_ips.tmp"
	while read -r ip; do
		[ -z "${ip}" ] && continue
		(
			if "${nc_tool}" -6 -w 3 -z "${ip}" 443 >/dev/null 2>&1; then
				printf "%-40s# %s\n" "${ip}" "${domain}" >>"./ipv6_cache_${domain}.tmp"
			fi
		) &
		cnt="$((cnt + 1))"
		hold="$((cnt % 50))"
		[ "${hold}" = "0" ] && wait
	done <"./cache_ips.tmp"
	wait
	if [ ! -s "./ipv6_cache_${domain}.tmp" ]; then
		printf "%s\n" "::: IPv6: no reachable IPs for ${domain} in cache, fallback to raw cache entries"
		"${awk_tool}" -v dom="${domain}" '$0~dom{print $1}' "./doh-ipv6.txt" |
			while read -r ip; do
				[ -z "${ip}" ] && continue
				printf "%-40s# %s\n" "${ip}" "${domain}" >>"./ipv6_cache_${domain}.tmp"
			done
	fi
done
"${cat_tool}" ipv4_cache_*.tmp >ipv4_cache.tmp
"${cat_tool}" ipv6_cache_*.tmp >ipv6_cache.tmp

# domain processing
#
cnt="0"
doh_start="$(date "+%s")"
doh_cnt="$("${awk_tool}" 'END{printf "%d",NR}' "./${input}" 2>/dev/null)"
printf "%s\n" "::: Start DOH-processing, overall domains: ${doh_cnt}"
while IFS= read -r domain; do
	[ -z "${domain}" ] && continue
	(
		domain_ok="false"
		noip="false"
		case " ${noip_domains} " in
		*" ${domain} "*)
			noip="true"
			;;
		esac
		out="$("${dig_tool}" +noall +answer +time=2 +tries=3 "${domain}" A "${domain}" AAAA 2>/dev/null)"
		if [ -n "${out}" ]; then
			ecs_out=""
			ecs_list=""
			[ "${noip}" = "true" ] && ecs_domains=""
			for sfx in ${ecs_domains}; do
				case "${domain}" in
				"${sfx}" | *."${sfx}")
					ecs_list="${ecs_ok}"
					break
					;;
				esac
			done
			for view in ${ecs_list}; do
				ecs_out="${ecs_out}
$("${dig_tool}" +noall +answer +time=2 +tries=2 +subnet="${view#*,}" @"${view%%,*}" "${domain}" A "${domain}" AAAA 2>/dev/null)"
			done
			ips="$(printf "%s\n#ECS#\n%s\n" "${out}" "${ecs_out}" | "${awk_tool}" '$0=="#ECS#"{ecs=1;next}($4=="A"||$4=="AAAA")&&!seen[$5]++{printf "%s%s ",(ecs?"e:":""),$5}')"
			if [ -n "${ips}" ]; then
				for ip in ${ips}; do
					sfx=""
					if [ "${ip#e:}" != "${ip}" ]; then
						ip="${ip#e:}"
						sfx="_ecs"
					fi
					case "$(ipcalc-ng -s --addrspace "${ip}" 2>/dev/null)" in
					"ADDRSPACE=Internet" | 'ADDRSPACE="Global Unicast"') ;;

					*)
						continue
						;;
					esac
					domain_ok="true"
					[ "${noip}" = "true" ] && break
					if [ "${ip##*:}" = "${ip}" ]; then
						printf "%-20s%s\n" "${ip}" "# ${domain}" >>"./ipv4${sfx}.tmp"
					else
						printf "%-40s%s\n" "${ip}" "# ${domain}" >>"./ipv6${sfx}.tmp"
					fi
				done
			fi
		fi
		if [ "${domain_ok}" = "true" ]; then
			printf "%s\n" "${domain}" >>./domains.tmp
		else
			printf "%s\n" "${domain}" >>./domains_abandoned.tmp
		fi
	) &
	cnt="$((cnt + 1))"
	hold1="$((cnt % 512))"
	hold2="$((cnt % 1024))"
	[ "${hold1}" = "0" ] && sleep 3
	[ "${hold2}" = "0" ] && wait
done <"${input}"
wait

# post-processing checks
#
if [ ! -s "./ipv4.tmp" ] || [ ! -s "./ipv6.tmp" ] || [ ! -s "./domains.tmp" ] || [ ! -f "./domains_abandoned.tmp" ]; then
	printf "%s\n" "ERR: empty output files in post-processing check"
	exit 1
fi
dom_cnt="$("${awk_tool}" 'END{printf "%d",NR}' "./domains.tmp" 2>/dev/null)"
if [ "${dom_cnt}" -lt "$((doh_cnt / 2))" ]; then
	printf "%s\n" "ERR: too many failed domains in post-processing check"
	exit 1
fi

# add static resolver IPs which are not (or no longer) published via DNS, active domains only
#
printf "%s" "${static_ips}" | "${awk_tool}" -F, '
FILENAME == ARGV[1] {
	ok[$1]
	next
}
$1 in ok {
	for (i=2; i<=NF; i++)
		if ($i ~ /:/)
			printf "%-40s# %s\n", $i, $1 >>"./ipv6.tmp"
		else
			printf "%-20s# %s\n", $i, $1 >>"./ipv4.tmp"
}
' "./domains.tmp" -

# add static DNSCrypt resolvers on port 443 (generated by dnscrypt-update.sh)
#
[ -s "${input_dnscrypt}" ] && "${awk_tool}" '
NF == 3 {
	if ($1 ~ /:/)
		printf "%-40s# dnscrypt:%s\n", $1, $2 >>"./ipv6.tmp"
	else
		printf "%-20s# dnscrypt:%s\n", $1, $2 >>"./ipv4.tmp"
}
' "${input_dnscrypt}"

# final sort/merge step (IPv4 + IPv6 with domain aggregation)
# IPv4
#
"${srt_tool}" -b -n -t. -k1,1 -k2,2 -k3,3 -k4,4 "./ipv4_cache.tmp" "./ipv4.tmp" "./ipv4_ecs.tmp" >"./doh-ipv4.raw"
"${awk_tool}" '
{
	match($0, /^([0-9\.]+)[[:space:]]+/, m)
	ip=m[1]
	match($0, /#[[:space:]]*(.*)$/, m2)
	domain=m2[1]
	gsub(/^ +| +$/, "", domain)
	if (domain != "" && !seen[ip,domain]++) {
		map[ip] = (map[ip] ? map[ip] ", " domain : domain)
	}
}
END {
	for (ip in map)
		printf "%-20s# %s\n", ip, map[ip]
}
' "./doh-ipv4.raw" | "${srt_tool}" -t. -k1,1n -k2,2n -k3,3n -k4,4n >"./doh-ipv4.txt"

# IPv6
#
"${srt_tool}" -b -k1,1 "./ipv6_cache.tmp" "./ipv6.tmp" "./ipv6_ecs.tmp" >"./doh-ipv6.raw"
"${awk_tool}" '
{
	match($0, /^([0-9a-fA-F:]+)[[:space:]]+/, m)
	ip=m[1]
	match($0, /#[[:space:]]*(.*)$/, m2)
	domain=m2[1]
	gsub(/^ +| +$/, "", domain)
	if (domain != "" && !seen[ip,domain]++) {
		map[ip] = (map[ip] ? map[ip] ", " domain : domain)
	}
}
END {
	for (ip in map)
		printf "%-40s# %s\n", ip, map[ip]
}
' "./doh-ipv6.raw" | "${srt_tool}" -k1,1 >"./doh-ipv6.txt"
"${srt_tool}" -b -u "./domains.tmp" >"./doh-domains.txt"
"${srt_tool}" -b -u "./domains_abandoned.tmp" >"./doh-domains_abandoned.txt"

# confirmation step, probe the IPv4/domain pairs with a real DoH request (example.com, type A)
# or, for DNSCrypt, with a query for the resolver certificate (TXT record, starts with the magic "DNSC"),
# already confirmed pairs are kept without a new probe as long as they are part of the regular list
#
"${awk_tool}" '
{
	ip=$1
	sub(/^[^#]*#[ \t]*/, "")
	n=split($0, dom, /,[ \t]*/)
	for (i=1; i<=n; i++) {
		if (FILENAME == ARGV[1])
			known[ip,dom[i]]
		else if ((ip,dom[i]) in known)
			print ip, dom[i] >"./confirmed.tmp"
		else
			print ip, dom[i] >"./probe.tmp"
	}
}
' "./doh-ipv4_confirmed.txt" "./doh-ipv4.txt"
printf "%s\n" "::: Start DOH-confirmation, known/new pairs: $("${awk_tool}" 'END{printf "%d",NR}' "./confirmed.tmp")/$("${awk_tool}" 'END{printf "%d",NR}' "./probe.tmp")"
cnt="0"
while read -r ip domain; do
	(
		if [ "${domain#dnscrypt:}" != "${domain}" ]; then
			provider="$("${awk_tool}" -v ip="${ip}" -v name="${domain#dnscrypt:}" '$1==ip&&$2==name{print $3;exit}' "${input_dnscrypt}")"
			[ -z "${provider}" ] && exit 0
			for mode in +notcp +tcp; do
				case "$("${dig_tool}" +short "${mode}" +time=3 +tries=2 -p 443 @"${ip}" "${provider}" TXT 2>/dev/null)" in
				*'"DNSC'*)
					printf "%s %s\n" "${ip}" "${domain}" >>"./confirmed.tmp"
					break
					;;
				esac
			done
			exit 0
		fi
		out="$("${curl_tool}" -s -o /dev/null --noproxy '*' --connect-timeout 3 --max-time 5 --resolve "${domain}:443:${ip}" \
			-H "accept: application/dns-message" -w '%{http_code} %{content_type}' "https://${domain}${doh_query}" 2>/dev/null)"
		case "${out}" in
		"200 application/dns-message"*)
			printf "%s %s\n" "${ip}" "${domain}" >>"./confirmed.tmp"
			;;
		esac
	) &
	cnt="$((cnt + 1))"
	hold="$((cnt % 100))"
	[ "${hold}" = "0" ] && wait
done <"./probe.tmp"
wait

# IPv4 by confirmed pair, IPv6 derived from the confirmed domains
#
for proto in 4 6; do
	"${awk_tool}" -v proto="${proto}" '
	FILENAME == ARGV[1] {
		ok[proto == 4 ? $1 " " $2 : $2]
		next
	}
	{
		ip=$1
		out=""
		sub(/^[^#]*#[ \t]*/, "")
		n=split($0, dom, /,[ \t]*/)
		for (i=1; i<=n; i++)
			if ((proto == 4 ? ip " " dom[i] : dom[i]) in ok)
				out=(out ? out ", " dom[i] : dom[i])
		if (out)
			printf (proto == 4 ? "%-20s# %s\n" : "%-40s# %s\n"), ip, out
	}
	' "./confirmed.tmp" "./doh-ipv${proto}.txt" >"./doh-ipv${proto}_confirmed.txt"
done

# prepare additional json output
#
"${awk_tool}" 'BEGIN{print "["} {printf "%s\"%s\"", (NR>1?",\n":""), $1} END{print "\n]"}' ./doh-ipv4.txt >./doh-ipv4.json
"${awk_tool}" 'BEGIN{print "["} {printf "%s\"%s\"", (NR>1?",\n":""), $1} END{print "\n]"}' ./doh-ipv6.txt >./doh-ipv6.json
"${awk_tool}" 'BEGIN{print "["} {printf "%s\"%s\"", (NR>1?",\n":""), $1} END{print "\n]"}' ./doh-ipv4_confirmed.txt >./doh-ipv4_confirmed.json
"${awk_tool}" 'BEGIN{print "["} {printf "%s\"%s\"", (NR>1?",\n":""), $1} END{print "\n]"}' ./doh-ipv6_confirmed.txt >./doh-ipv6_confirmed.json
"${awk_tool}" 'BEGIN{print "["} {printf "%s\"%s\"", (NR>1?",\n":""), $1} END{print "\n]"}' ./doh-domains.txt >./doh-domains.json
"${awk_tool}" 'BEGIN{print "["} {printf "%s\"%s\"", (NR>1?",\n":""), $1} END{print "\n]"}' ./doh-domains_abandoned.txt >./doh-domains_abandoned.json

# final stats output
#
cnt_cache_tmpv4="$("${awk_tool}" 'END{printf "%d",NR}' "./ipv4_cache.tmp" 2>/dev/null)"
cnt_cache_tmpv6="$("${awk_tool}" 'END{printf "%d",NR}' "./ipv6_cache.tmp" 2>/dev/null)"
cnt_tmpv4="$("${awk_tool}" 'END{printf "%d",NR}' "./ipv4_cache.tmp" "./ipv4.tmp" "./ipv4_ecs.tmp" 2>/dev/null)"
cnt_tmpv6="$("${awk_tool}" 'END{printf "%d",NR}' "./ipv6_cache.tmp" "./ipv6.tmp" "./ipv6_ecs.tmp" 2>/dev/null)"
cnt_ecsv4="$("${awk_tool}" 'FILENAME!="./ipv4_ecs.tmp"{b[$1];next}!($1 in b)&&!s[$1]++{c++}END{printf "%d",c}' "./ipv4_cache.tmp" "./ipv4.tmp" "./ipv4_ecs.tmp" 2>/dev/null)"
cnt_ecsv6="$("${awk_tool}" 'FILENAME!="./ipv6_ecs.tmp"{b[$1];next}!($1 in b)&&!s[$1]++{c++}END{printf "%d",c}' "./ipv6_cache.tmp" "./ipv6.tmp" "./ipv6_ecs.tmp" 2>/dev/null)"
cnt_ipv4="$("${awk_tool}" 'END{printf "%d",NR}' "./doh-ipv4.txt" 2>/dev/null)"
cnt_ipv6="$("${awk_tool}" 'END{printf "%d",NR}' "./doh-ipv6.txt" 2>/dev/null)"
cnt_conf4="$("${awk_tool}" 'END{printf "%d",NR}' "./doh-ipv4_confirmed.txt" 2>/dev/null)"
cnt_conf6="$("${awk_tool}" 'END{printf "%d",NR}' "./doh-ipv6_confirmed.txt" 2>/dev/null)"
doh_end="$(date "+%s")"
doh_duration="$(((doh_end - doh_start) / 60))m $(((doh_end - doh_start) % 60))s"
printf "%s\n" "::: Finished DOH-processing, duration: ${doh_duration}, cachev4/cachev6: ${cnt_cache_tmpv4}/${cnt_cache_tmpv6}, all/unique IPv4: ${cnt_tmpv4}/${cnt_ipv4}, all/unique IPv6: ${cnt_tmpv6}/${cnt_ipv6}, ECS-only IPv4/IPv6: ${cnt_ecsv4}/${cnt_ecsv6}, confirmed IPv4/IPv6: ${cnt_conf4}/${cnt_conf6}"
