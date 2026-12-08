#!/usr/bin/env bash
# Exercise the TBC CLI end-to-end with a fixture instead of the live Blizzard CDN.
set -euo pipefail

updater="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/update_toc_versions.sh"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
cd "$work"
mkdir bin fixtures

cat > bin/curl <<'MOCK'
#!/usr/bin/env bash
case "${*: -1}" in
    */wow_anniversary/versions)
        printf 'Region!STRING:0|VersionsName!STRING:0\nus|2.5.6.12345\n'
        ;;
    *) exit 1 ;;
esac
MOCK
chmod +x bin/curl
export PATH="$work/bin:$PATH"

printf '## Interface: 20505\n## Title: PhDamage\n' > fixtures/bare.toc
printf '## Interface: 120107, 20505, 120001\n' > fixtures/mixed.toc
printf '## Interface: 120107, 120001\n' > fixtures/retail.toc
printf '## Interface: 120107\n## Interface-BCC: 20505\n## Interface-TBC: 20504\n' > fixtures/suffixed.toc
cp -R fixtures original

bash "$updater" --flavor tbc --path fixtures --dry-run > dry-run.log
grep -Fq '## Interface: 20505 -> 20506 (dry-run)' dry-run.log
diff -r original fixtures

bash "$updater" --flavor tbc --path fixtures
diff -u <(printf '## Interface: 20506\n## Title: PhDamage\n') fixtures/bare.toc
diff -u <(printf '## Interface: 120107, 20506, 120001\n') fixtures/mixed.toc
diff -u original/retail.toc fixtures/retail.toc
diff -u <(printf '## Interface: 120107\n## Interface-BCC: 20506\n## Interface-TBC: 20506\n') fixtures/suffixed.toc

bash "$updater" --flavor tbc --path fixtures > repeat.log
grep -Fq 'No changes needed' repeat.log
printf 'TOC updater TBC regression checks passed.\n'
