#!/bin/sh
set -eu
out=$1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

day=86400
hour=3600
year=$((365 * day))

epoch() {
    date -u -d "$1" +%s
}

stamp() {
    date -u -d "@$1" +%Y%m%d%H%M%SZ
}

maximum_leaf_validity=$((825 * day + hour))
validity_limit_start=$(epoch 2019-06-30T23:00:00Z)
valid_from=$(( $(date -u +%s) - day ))
valid_until=$((valid_from + 825 * day))
ca_until=$((valid_from + 100 * year))
expired_from=$(epoch 2000-01-01T00:00:00Z)
expired_until=$((expired_from + year))

ca() {
    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout "$work/$1.key" -out "$work/$1.pem" \
        -subj "/CN=$2" -not_before "$(stamp $valid_from)" -not_after "$(stamp $ca_until)" \
        -addext basicConstraints=critical,CA:TRUE -addext keyUsage=critical,keyCertSign,cRLSign
}

serial=1
leaf() {
    openssl req -new -key "$out/key.pem" -subj "/CN=$2" -out "$work/$1.csr"
    printf 'basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=%s\n%s' "${7:-serverAuth}" "$6" > "$work/$1.ext"
    openssl x509 -req -in "$work/$1.csr" -CA "$work/$3.pem" -CAkey "$work/$3.key" -set_serial $serial \
        -not_before "$(stamp $4)" -not_after "$(stamp $5)" -extfile "$work/$1.ext" -out "$out/$1.pem"
    serial=$((serial + 1))
}

san() {
    printf 'subjectAltName=%s\n' "$1"
}

openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$out/key.pem"
ca ca "Server Trust Test CA"
ca other-ca "Server Trust Untrusted CA"
cp "$work/ca.pem" "$out/ca.pem"
localhost=$(san DNS:localhost,IP:127.0.0.1)
leaf localhost localhost ca $valid_from $valid_until "$localhost"
leaf expired localhost ca $expired_from $expired_until "$localhost"
leaf mismatch mismatch.invalid ca $valid_from $valid_until "$(san DNS:mismatch.invalid)"
leaf untrusted localhost other-ca $valid_from $valid_until "$localhost"
leaf revocable localhost ca $valid_from $valid_until "$localhost
authorityInfoAccess=OCSP;URI:http://ocsp.invalid/
crlDistributionPoints=URI:http://crl.invalid/ca.crl"
leaf wildcard '*.example.test' ca $valid_from $valid_until "$(san 'DNS:*.example.test')"
leaf partial-wildcard 'f*.example.test' ca $valid_from $valid_until "$(san 'DNS:f*.example.test')"
leaf wildcard-localhost '*.localhost' ca $valid_from $valid_until "$(san 'DNS:*.localhost')"
leaf ip-as-dns 127.0.0.1 ca $valid_from $valid_until "$(san DNS:127.0.0.1)"
leaf common-name-only localhost ca $valid_from $valid_until ""
leaf common-name-ip-only 127.0.0.1 ca $valid_from $valid_until ""
leaf client-usage localhost ca $valid_from $valid_until "$localhost" clientAuth
leaf common-name-beside-san localhost ca $valid_from $valid_until "$(san DNS:mismatch.invalid)"
leaf longest-validity localhost ca $valid_from $((valid_from + maximum_leaf_validity)) "$localhost"
leaf validity-too-long localhost ca $valid_from $((valid_from + maximum_leaf_validity + 1)) "$localhost"
leaf long-validity-before-limit localhost ca $((validity_limit_start - 1)) $valid_until "$localhost"
leaf long-validity-from-limit localhost ca $validity_limit_start $valid_until "$localhost"
