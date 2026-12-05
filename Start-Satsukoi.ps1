param([switch]$VerifyOnly, [switch]$PrepareOnly)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
function Get-PatchFileHash {
    param([string]$LiteralPath, [string]$Algorithm)
    $stream = [IO.File]::OpenRead($LiteralPath)
    $hasher = [Security.Cryptography.SHA256]::Create()
    try { $digest = [BitConverter]::ToString($hasher.ComputeHash($stream)).Replace('-','') }
    finally { $hasher.Dispose(); $stream.Dispose() }
    return [pscustomobject]@{ Hash=$digest }
}
try {
    $patchDir = $PSScriptRoot
    $gameDir = Split-Path -Parent $patchDir
    $sjis = [Text.Encoding]::GetEncoding(932)
    if ($sjis.GetString($sjis.GetBytes($gameDir)) -cne $gameDir) { throw '게임 폴더 경로에 한글 등 지원하지 않는 문자가 있습니다. 영문 경로로 옮겨 주세요.' }
    $manifest = Get-Content -LiteralPath (Join-Path $patchDir 'manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $exe = Join-Path $gameDir 'satsukoi.exe'
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { throw 'satsukoi.exe가 있는 원본 게임 폴더에 패치 파일을 넣어 주세요.' }
    if ((Get-PatchFileHash -LiteralPath $exe -Algorithm SHA256).Hash -ne $manifest.supported_exe_sha256) { throw '지원하는 일본어 Windows DVD판 실행 파일과 다릅니다.' }
    foreach ($name in @('data.xp3','event.xp3','voice.xp3','video.xp3','patch.xp3')) {
        if (-not (Test-Path -LiteralPath (Join-Path $gameDir $name) -PathType Leaf)) { throw ('원본 게임 파일이 없습니다: ' + $name) }
    }
    if ((Get-PatchFileHash -LiteralPath (Join-Path $gameDir 'patch.xp3') -Algorithm SHA256).Hash -ne $manifest.supported_patch_sha256) { throw '공식 1.10 업데이트가 적용된 게임이 필요합니다.' }
    foreach ($entry in $manifest.files) {
        $path = Join-Path $gameDir ($entry.path.Replace('/', '\'))
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw ('패치 파일이 없습니다: ' + $entry.path) }
        if ($VerifyOnly -or $entry.path -match '/(runtime|official-dll)/' -or $entry.path.EndsWith('startup-ko.tjs')) {
            if ((Get-PatchFileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $entry.sha256) { throw ('패치 파일 검사가 실패했습니다: ' + $entry.path) }
        }
    }
    if ($VerifyOnly) {
        [pscustomobject]@{status='verified'; version=$manifest.version; files=$manifest.files.Count; steam_init='not applicable: verified DVD executable'} | ConvertTo-Json -Compress
        exit 0
    }
    foreach ($entry in $manifest.official_dll_updates) {
        $target = Join-Path $gameDir ('plugin\' + $entry.name)
        if (-not (Test-Path -LiteralPath $target)) { throw ('원본 플러그인이 없습니다: ' + $entry.name) }
        $currentHash = (Get-PatchFileHash -LiteralPath $target -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($currentHash -eq $entry.patched_sha256) { continue }
        if ($currentHash -ne $entry.original_sha256) { throw ('알 수 없는 플러그인 버전입니다. 덮어쓰지 않았습니다: ' + $entry.name) }
        $backup = Join-Path $patchDir ('backup-original\plugin\' + $entry.name)
        if (Test-Path -LiteralPath $backup) {
            if ((Get-PatchFileHash -LiteralPath $backup -Algorithm SHA256).Hash -ne $entry.original_sha256) { throw ('기존 백업 내용이 다릅니다: ' + $entry.name) }
        } else {
            New-Item -ItemType Directory -Path (Split-Path -Parent $backup) -Force | Out-Null
            Copy-Item -LiteralPath $target -Destination $backup
        }
        Copy-Item -LiteralPath (Join-Path $patchDir ('official-dll\' + $entry.name)) -Destination $target -Force
        if ((Get-PatchFileHash -LiteralPath $target -Algorithm SHA256).Hash -ne $entry.patched_sha256) { throw ('플러그인 적용 확인 실패: ' + $entry.name) }
    }
    if ($PrepareOnly) { Write-Output 'PATCH_PREPARED'; exit 0 }
    $saveDir = Join-Path $gameDir 'save'
    $tempDir = Join-Path $patchDir 'temp'
    New-Item -ItemType Directory -Path $saveDir,$tempDir -Force | Out-Null
    $env:TEMP=$tempDir
    $env:TMP=$tempDir
    $startup = Join-Path $patchDir 'startup-ko.tjs'
    $startupUri = 'file://./' + $startup.Replace('\','/').Replace(':','')
    $le = Join-Path $patchDir 'runtime\LEProc.exe'
    $argsLE = @('-runas','9769c15c-834f-49dd-8f0b-4bdcc8f7ed66',('"' + $exe + '"'),('"-datapath=\"' + $saveDir + '\""'),('"-startup=\"' + $startupUri + '\""'))
    Start-Process -FilePath $le -ArgumentList $argsLE -WorkingDirectory $gameDir -WindowStyle Normal
    exit 0
} catch {
    Write-Host ('[사츠코이 한국어 패치] ' + $_.Exception.Message)
    exit 1
}
