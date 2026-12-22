param($Destination = "build/windows/x64/runner/Release")
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force build/tools | Out-Null
function Save-JugniComponent($url, $digest, $path) {
    if ($digest -notmatch '^[a-f0-9]{64}$') { throw "Missing checksum for $url" }
    Invoke-WebRequest $url -OutFile "$path.tmp"
    if ((Get-FileHash "$path.tmp").Hash -ne $digest) { throw "Checksum failed for $url" }
    Move-Item -LiteralPath "$path.tmp" -Destination $path -Force
}
$release = Invoke-RestMethod https://api.github.com/repos/yt-dlp/yt-dlp/releases/latest
$asset = $release.assets | Where-Object name -eq 'yt-dlp.exe'
Save-JugniComponent $asset.browser_download_url ($asset.digest -replace '^sha256:', '') "$Destination/yt-dlp.exe"
$node = 'https://nodejs.org/dist/latest-v24.x'
$sums = Invoke-RestMethod "$node/SHASUMS256.txt"
$digest = [regex]::Match($sums,'(?m)^([a-f0-9]{64})\s+win-x64/node.exe').Groups[1].Value
Save-JugniComponent "$node/win-x64/node.exe" $digest "$Destination/node.exe"
$version = & "$Destination/node.exe" --version
Invoke-WebRequest "https://raw.githubusercontent.com/nodejs/node/$version/LICENSE" -OutFile "$Destination/Node-LICENSE.txt"
$ffmpeg = 'https://www.gyan.dev/ffmpeg/builds/ffmpeg-release-essentials.zip'
Save-JugniComponent $ffmpeg ((Invoke-RestMethod "$ffmpeg.sha256").Trim() -split '\s+')[0] build/tools/ffmpeg.zip
$extract = New-Item -ItemType Directory -Path "build/tools/ffmpeg-$([guid]::NewGuid())"
Expand-Archive build/tools/ffmpeg.zip $extract.FullName -Force
Get-ChildItem $extract.FullName -Recurse -Include ffmpeg.exe,ffprobe.exe | Copy-Item -Destination $Destination -Force
Copy-Item LICENSE,README.md,cloud_sync.md -Destination $Destination -Force
New-Item -ItemType Directory -Force "$Destination/src" | Out-Null
Copy-Item src/logo.png -Destination "$Destination/src" -Force
New-Item -ItemType Directory -Force "$Destination/supabase" | Out-Null
Copy-Item supabase/config.toml,supabase/functions,supabase/migrations -Destination "$Destination/supabase" -Recurse -Force
New-Item -ItemType Directory -Force "$Destination/docs" | Out-Null
Copy-Item docs/BUILDING.md,docs/SYNC_FORMAT.md -Destination "$Destination/docs" -Force
Copy-Item docs/screenshots -Destination "$Destination/docs" -Recurse -Force
Get-ChildItem $extract.FullName -Recurse -Filter LICENSE | Select-Object -First 1 | Copy-Item -Destination "$Destination/FFmpeg-LICENSE.txt" -Force
