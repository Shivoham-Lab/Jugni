param($Destination = "build/windows/x64/runner/Release")
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force build/tools | Out-Null
Invoke-WebRequest https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe -OutFile "$Destination/yt-dlp.exe"
Invoke-WebRequest https://www.gyan.dev/ffmpeg/builds/ffmpeg-release-essentials.zip -OutFile build/tools/ffmpeg.zip
Expand-Archive build/tools/ffmpeg.zip build/tools -Force
Get-ChildItem build/tools -Recurse -Include ffmpeg.exe,ffprobe.exe | Copy-Item -Destination $Destination -Force
Copy-Item LICENSE,README.md -Destination $Destination -Force
Get-ChildItem build/tools -Recurse -Filter LICENSE | Select-Object -First 1 | Copy-Item -Destination "$Destination/FFmpeg-LICENSE.txt" -Force
