# Run on the Windows runner after python tool/package_native.py windows:
# pwsh -File scripts/package-windows.ps1 -Directory dist/native/windows
param(
    [Parameter(Mandatory)][string]$Directory,
    [string]$SigntoolArgs = '',
    [string]$TimestampUrl = 'http://timestamp.digicert.com'
)
$ErrorActionPreference = 'Stop'
$Directory = (Resolve-Path -LiteralPath $Directory).Path
$archives = @(Get-ChildItem -LiteralPath $Directory -File -Filter '*.zip')
if ($archives.Count -ne 1 -or $archives[0].BaseName -notmatch '^OnAgents-(\d+\.\d+\.\d+\+\d+)-windows-[a-f0-9]{12}$') {
    throw 'Expected exactly one Windows candidate ZIP'
}
$version = $Matches[1]
$base = "$($archives[0].BaseName)-setup"
$compiler = "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe"
if (!(Test-Path -LiteralPath $compiler)) {
    $compiler = (Get-Command ISCC.exe -ErrorAction Stop).Source
}
$signtool = $null
if ($SigntoolArgs.Trim()) {
    $signtool = (Get-Command signtool.exe -ErrorAction SilentlyContinue).Source
    if (!$signtool) {
        $signtool = Get-ChildItem "${env:ProgramFiles(x86)}\Windows Kits\10\bin" -Recurse -Filter signtool.exe -ErrorAction Stop |
            Where-Object { $_.FullName -match '\\x64\\' } |
            Sort-Object FullName -Descending | Select-Object -First 1 -ExpandProperty FullName
    }
    if (!$signtool) { throw 'signtool.exe not found for Authenticode signing' }
}

function Invoke-SilentSetup([string]$Path, [string]$Options = '') {
    $process = Start-Process -FilePath $Path -ArgumentList "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- $Options" -PassThru -Wait
    if ($process.ExitCode -ne 0) { throw "$Path exited with $($process.ExitCode)" }
}

$work = (New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid()))).FullName
try {
    Expand-Archive -LiteralPath $archives[0].FullName -DestinationPath $work
    $app = "$work\OnAgents"
    # Bundle the app-local release CRT so clean machines need no global installation.
    $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
    $vs = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if (!$vs) { throw 'Visual Studio C++ tools missing' }
    $crt = Get-Item "$vs\VC\Redist\MSVC\*\x64\Microsoft.VC*.CRT" |
        Sort-Object { $_.Parent.Parent.Name -as [version] } -Descending | Select-Object -First 1
    if (!$crt) { throw 'Missing x64 Visual C++ redistributable' }
    Copy-Item "$($crt.FullName)\*.dll" -Destination $app
    foreach ($file in 'onagents.exe','onagents-host.exe','flutter_windows.dll','data\app.so','data\icudtl.dat','msvcp140.dll','vcruntime140.dll') {
        if (!(Test-Path -LiteralPath "$app\$file" -PathType Leaf)) { throw "Missing $file" }
    }
    $signedFlag = ''
    $isccExtra = @()
    if ($signtool) {
        foreach ($bin in @('onagents.exe', 'onagents-host.exe', 'onagents-updater.exe')) {
            if (!(Test-Path -LiteralPath "$app\$bin" -PathType Leaf)) { continue }
            & $signtool sign ($SigntoolArgs -split '\s+') /fd SHA256 /tr $TimestampUrl /td SHA256 "$app\$bin"
            if ($LASTEXITCODE -ne 0) { throw "Authenticode signing failed for $bin" }
            & $signtool verify /pa "$app\$bin"
            if ($LASTEXITCODE -ne 0) { throw "Authenticode verification failed for $bin" }
        }
        $signedFlag = "SignTool=inno_sign`nSignedUninstaller=yes`n"
        $isccExtra = @("/S`"inno_sign=$signtool sign $SigntoolArgs /fd SHA256 /tr $TimestampUrl /td SHA256 `$f`"")
    }

    @"
[Setup]
AppId=OnAgents
AppName=OnAgents
AppVersion=$version
DefaultDirName={localappdata}\Programs\OnAgents
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
UninstallDisplayIcon={app}\onagents.exe
OutputDir=$work
OutputBaseFilename=$base
${signedFlag}Compression=lzma2
SolidCompression=yes
[Files]
Source: "$app\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs
[Icons]
Name: "{userprograms}\OnAgents"; Filename: "{app}\onagents.exe"; WorkingDir: "{app}"
[Run]
Filename: "{app}\onagents.exe"; Description: "Launch OnAgents"; Flags: nowait postinstall skipifsilent
"@ | Set-Content -LiteralPath "$work\setup.iss" -Encoding utf8BOM
    & $compiler /Qp @isccExtra "$work\setup.iss"
    if ($LASTEXITCODE -ne 0) { throw 'Inno Setup compilation failed' }

    $setup = "$work\$base.exe"
    if ($signtool) {
        & $signtool verify /pa $setup
        if ($LASTEXITCODE -ne 0) { throw 'Signed setup failed signtool verify' }
    }
    $installed = "$work\Test Install"
    Invoke-SilentSetup $setup "/DIR=`"$installed`""
    try {
        foreach ($source in Get-ChildItem -LiteralPath $app -File -Recurse -Force) {
            $destination = Join-Path $installed ([IO.Path]::GetRelativePath($app, $source.FullName))
            if ((Get-FileHash -LiteralPath $source.FullName).Hash -ne (Get-FileHash -LiteralPath $destination).Hash) {
                throw "Installed file differs: $destination"
            }
        }
    } finally {
        Invoke-SilentSetup "$installed\unins000.exe"
    }
    if (Test-Path -LiteralPath "$installed\onagents.exe") { throw 'Uninstall left the client behind' }
    if (Test-Path -LiteralPath "$installed\onagents-host.exe") { throw 'Uninstall left the host behind' }
    $hash = (Get-FileHash -LiteralPath $setup -Algorithm SHA256).Hash.ToLowerInvariant()
    Move-Item -LiteralPath $setup -Destination "$Directory\$base.exe" -Force
    [IO.File]::WriteAllText("$Directory\SHA256SUMS", "$hash  $base.exe`n")
} finally {
    Remove-Item -LiteralPath $work -Recurse -Force
}
