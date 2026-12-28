#requires -Version 7.0
[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$BaseZip,
  [Parameter(Mandatory)][string]$OutputRoot,
  [switch]$ReusePayload,
  [switch]$PayloadOnly
)
$ErrorActionPreference = 'Stop'
$repo = (Get-Item $PSScriptRoot).Parent.Parent.Parent.FullName
$out = [IO.Path]::GetFullPath($OutputRoot)
$version = '0.2.5-custom.7'
$payload = Join-Path $out 'payload.zip'
$baseHash = 'B56D6DD36D5790071A3472D2A70EE05A4D696061CFB123674FE1753F5529A172'
$zipName = "ClaudeCpp-$version-Setup-win-x64.zip"
function Invoke-CheckedBuild([string]$Tool,[string[]]$Arguments) {
    & $Tool @Arguments
    if ($LASTEXITCODE -ne 0) { throw "Build failed: $Tool (exit $LASTEXITCODE)" }
}
function Get-Digest([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() }
[void][IO.Directory]::CreateDirectory($out)
Push-Location $repo
try {
    if (!$ReusePayload) {
        if ((Get-Digest $BaseZip) -ne $baseHash) { throw 'Unexpected custom.6 distribution archive.' }
        $build = Join-Path $out ('build-' + [guid]::NewGuid().ToString('N').Substring(0,8))
        $app = Join-Path $build 'Claude C++'
        # Never copy an installed tree, a profile, a VM disk or a user's download data.
        [IO.Compression.ZipFile]::ExtractToDirectory($BaseZip, $build)
        $before = @(Get-ChildItem -LiteralPath $app -File -Recurse -Force)
        if ($before.Count -ne 3420 -or (Test-Path -LiteralPath "$app\Profile")) { throw 'Unexpected base payload.' }
        Invoke-CheckedBuild 'node' @('ui/scripts/verify-build.mjs')
        Invoke-CheckedBuild 'dotnet' @('publish','desktop/windows/Cage.Windows.csproj','-c','Release','-r','win-x64','--self-contained','true','-p:EnableWindowsTargeting=true','-p:PublishSingleFile=true','-p:RestoreLockedMode=true','-p:AssemblyName=Claude C++',"-p:Version=$version","-p:InformationalVersion=$version",'-p:DebugType=None','-p:DebugSymbols=false','-o', $app)
        $tags='external_hcs,external_wsl2,yq_noxml,yq_nolua,yq_noini,yq_nohcl,yq_notoml,yq_noprops,yq_nocsv,yq_nouri,yq_nobase64,yq_nosh,yq_noshell'
        $limaVersion=(Get-Content 'internal/limaembed/lima-version' -Raw).Trim()
        $ldflags="-s -w -X github.com/Lee-xeo/Claude-Cage/internal/version.Version=$version -X github.com/lima-vm/lima/v2/pkg/version.Version=$limaVersion"
        $backend = Join-Path $app 'resources\cage.exe'
        $env:CGO_ENABLED='0'
        $env:GOOS='windows'
        $env:GOARCH='amd64'
        Invoke-CheckedBuild 'go' @('build','-trimpath','-tags',$tags,'-ldflags',$ldflags,'-o',$backend,'./cmd/cage')
        Invoke-CheckedBuild $backend @('verify-vm-assets')
        Invoke-CheckedBuild $backend @('verify-web-assets')
        $meta = Get-Content "$app\CUSTOM-BUILD.json" -Raw | ConvertFrom-Json
        $meta.version = $version
        $meta | Add-Member -NotePropertyName baseZipSha256 -NotePropertyValue $baseHash.ToLowerInvariant()
        foreach ($asset in $meta.files) {
            $digest=Get-Digest (Join-Path $app $asset.path)
            if ($asset.path -notin @('resources/cage.exe','Claude C++.exe') -and $digest -ne $asset.sha256) { throw "Unexpected asset: $($asset.path)" }
            $asset.sha256=$digest
        }
        $meta | ConvertTo-Json -Depth 6 | Set-Content "$app\CUSTOM-BUILD.json" -Encoding utf8
        [IO.File]::WriteAllText("$app\version.txt",$version)
        Copy-Item -LiteralPath "$PSScriptRoot\Readme.txt" -Destination "$app\README-CUSTOM.txt" -Force
        if ((Get-Digest "$app\resources\runtime\MicrosoftEdgeWebView2RuntimeInstallerX64.exe") -ne (Get-Content packaging/windows/dependencies.json -Raw | ConvertFrom-Json).webview2.hash) { throw 'Unexpected WebView2 package.' }
        $after = @(Get-ChildItem -LiteralPath $app -File -Recurse -Force)
        if (Compare-Object $before.FullName $after.FullName) { throw 'Unexpected files in distribution.' }
        $tmp = "$build\payload.zip"
        [IO.Compression.ZipFile]::CreateFromDirectory($app,$tmp,[IO.Compression.CompressionLevel]::Optimal,$false)
        [IO.File]::Move($tmp,$payload,$true)
        [IO.File]::WriteAllText("$out\payload.sha256",(Get-Digest $payload))
        [IO.File]::WriteAllText("$out\payload.source",$app)
    }
    if ($PayloadOnly) { return }
    $hash=Get-Digest $payload
    if ($hash -ne [IO.File]::ReadAllText("$out\payload.sha256")) { throw 'Payload SHA-256 mismatch.' }
    $app=[IO.File]::ReadAllText("$out\payload.source")
    $csc=Join-Path (Split-Path (Get-Command dotnet).Source -Parent) ("sdk\"+(& dotnet --version)+"\Roslyn\bincore\csc.dll")
    $fw=Join-Path $env:windir 'Microsoft.NET\Framework64\v4.0.30319'
    $refs=@('mscorlib','System','System.Core','System.Xml','System.Xaml','System.Drawing','System.Windows.Forms','System.IO.Compression','System.Web.Extensions','Microsoft.CSharp','WPF\WindowsBase','WPF\PresentationCore','WPF\PresentationFramework') | ForEach-Object { "/r:$fw\$_.dll" }
    $dist = Join-Path $out 'package'
    [void][IO.Directory]::CreateDirectory($dist)
    $exe=Join-Path $dist 'ClaudeCpp-Setup.exe'
    $backendHash=Get-Digest "$app\resources\cage.exe"
    $shellHash=Get-Digest "$app\Claude C++.exe"
    $webHash=(Get-Content packaging/windows/dependencies.json -Raw | ConvertFrom-Json).webview2.hash
    $archive=[IO.Compression.ZipFile]::OpenRead($payload)
    try { $bytes=($archive.Entries | Measure-Object Length -Sum).Sum } finally { $archive.Dispose() }
    [IO.File]::WriteAllText("$out\Info.cs", "internal static class Info { public const string Version=""$version"", Payload=""$hash"", Backend=""$backendHash"", Launcher=""$shellHash"", WebView=""$webHash""; public const long Bytes=$bytes; }")
    $options=@($csc,'/nologo','/noconfig','/nostdlib+','/utf8output','/codepage:65001','/langversion:latest','/target:winexe','/platform:x64','/optimize+','/deterministic+',"/out:$exe",'/win32icon:packaging/windows/Cage.ico','/win32manifest:desktop/windows/app.manifest',"/resource:$payload,payload.zip","/resource:$PSScriptRoot\Window.xaml,Window.xaml",'/resource:ui/src/logo.png,logo.png') + $refs + @("$out\Info.cs","$PSScriptRoot\Setup.cs","$PSScriptRoot\Window.cs",'desktop/windows/DownloadLocation.cs')
    Invoke-CheckedBuild 'dotnet' $options
    $zipTemp="$out\$zipName.tmp-"+[guid]::NewGuid().ToString('N')
    $archive=[IO.Compression.ZipFile]::Open($zipTemp,[IO.Compression.ZipArchiveMode]::Create)
    try {
        [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive,$exe,'ClaudeCpp-Setup.exe',[IO.Compression.CompressionLevel]::NoCompression)
        [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive,"$PSScriptRoot\Readme.txt",'安装说明.txt')
    } finally { $archive.Dispose() }
    [IO.File]::Move($zipTemp,"$out\$zipName",$true)
    $digest=Get-Digest "$out\$zipName"
    [IO.File]::WriteAllText("$out\$zipName.sha256","$digest  $zipName" + [Environment]::NewLine)
    Write-Output "$digest  $out\$zipName"
} finally { Pop-Location }
