const manifest_url = "https://piston-meta.mojang.com/mc/game/version_manifest_v2.json"
const min_age = 12hr

def fetch-jars [rel: record] {
  if not ($rel.url | str starts-with "https://piston-meta.mojang.com/") {
    error make { msg: $"unexpected version URL for ($rel.id): ($rel.url)" }
  }
  let raw = http get --raw $rel.url
  let digest = $raw | ^sha1sum | split row " " | first
  if $digest != $rel.sha1 {
    error make { msg: $"manifest SHA-1 mismatch for ($rel.id): expected ($rel.sha1), got ($digest)" }
  }
  let version = $raw | from json
  { client: $version.downloads.client.sha1, server: $version.downloads.server?.sha1? }
    | transpose kind sha1
    | where sha1 != null
    | transpose --header-row --as-record
}

def main [target: string] {
  let manifest = http get $manifest_url
  let existing = open versions.json | get versions
  let releases = $manifest.versions | where type == release

  let target_entry = $releases | where id == $target | first
  let target_time = $target_entry.releaseTime | into datetime
  if ((date now) - $target_time) < $min_age {
    error make { msg: $"release ($target) is younger than ($min_age)" }
  }

  let versions = $releases
    | where { ($in.id in $existing) or (($in.releaseTime | into datetime) <= $target_time) }
    | sort-by releaseTime id --reverse --natural # 1.4.5 & 1.4.6 have the same releaseTime
    | reduce --fold {} {|rel, acc|
        let jars = if ($rel.id in $existing) { $existing | get $rel.id } else { fetch-jars $rel }
        $acc | merge { $rel.id: $jars }
      }

  { latest: $target, versions: $versions }
    | to json --indent 2
    | $in + "\n"
    | save --force versions.json
}
