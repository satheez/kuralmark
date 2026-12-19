# Builds Kuralmark for Windows. Run from a PowerShell prompt, with the .NET 10 SDK installed:
#   ./windows/build.ps1        tests, then builds windows/out/x64/Kuralmark.exe
#   ./windows/build.ps1 -Zip   also makes dist/Kuralmark-<version>-windows-x64.zip for a release
param([switch]$Zip, [switch]$SkipTests)
$ErrorActionPreference = "Stop"
# Works from the windows folder, and goes back to where it was started when it ends.
Push-Location $PSScriptRoot
try {

    if (-not $SkipTests) {
        Write-Host "→ Testing (the cases in shared/tests)…"
        dotnet test Kuralmark.Tests/Kuralmark.Tests.csproj -c Release
        if ($LASTEXITCODE -ne 0) { throw "The tests failed, so nothing was built." }
    }

    Write-Host "→ Building Kuralmark…"
    if (Test-Path out/x64) { Remove-Item -Recurse -Force out/x64 }
    dotnet publish Kuralmark/Kuralmark.csproj -c Release -r win-x64 --self-contained true `
      -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:EnableCompressionInSingleFile=true `
      -p:DebugType=none -o out/x64
    if ($LASTEXITCODE -ne 0) { throw "The build failed." }
    if (-not (Test-Path out/x64/ocr/tesseract50.dll)) { throw "The text-reading library (ocr/tesseract50.dll) is missing from the build." }

    # Tesseract needs the Visual C++ runtime. Most PCs have it, but a copy next to it (Microsoft's "local
    # deployment") means reading text works on the ones that don't. It comes from Visual Studio's redistributable
    # files when Visual Studio is installed, as it is on GitHub's Windows machines.
    $vswhere = Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer\vswhere.exe"
    $crt = $null
    if (Test-Path $vswhere) {
        $vs = & $vswhere -latest -products * -property installationPath
        if ($vs) {
            $crt = Get-ChildItem (Join-Path $vs "VC\Redist\MSVC") -Directory -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -match '^\d+\.\d+\.\d+$' } |
                Sort-Object { [version]$_.Name } -Descending |
                ForEach-Object { Get-ChildItem (Join-Path $_.FullName "x64") -Directory -Filter "Microsoft.VC*.CRT" -ErrorAction SilentlyContinue } |
                Select-Object -First 1
        }
    }
    if ($crt) {
        foreach ($dll in "msvcp140.dll", "vcruntime140.dll", "vcruntime140_1.dll") {
            Copy-Item (Join-Path $crt.FullName $dll) out/x64/ocr/
        }
        Write-Host "→ Added the Visual C++ runtime from $($crt.FullName)"
    } else {
        Write-Warning "Visual Studio's Visual C++ runtime files weren't found, so reading text from pictures will need the Visual C++ Redistributable on the PC."
    }
    Write-Host "✓ Built windows/out/x64/Kuralmark.exe"

    if ($Zip) {
        $version = ([xml](Get-Content Directory.Build.props)).Project.PropertyGroup.Version
        New-Item -ItemType Directory -Force ../dist | Out-Null
        $zipPath = "../dist/Kuralmark-$version-windows-x64.zip"
        if (Test-Path $zipPath) { Remove-Item $zipPath }
        $pack = Join-Path ([IO.Path]::GetTempPath()) "Kuralmark-pack"
        if (Test-Path $pack) { Remove-Item -Recurse -Force $pack }
        New-Item -ItemType Directory $pack | Out-Null
        Copy-Item -Recurse out/x64 (Join-Path $pack "Kuralmark")
        Compress-Archive -Path (Join-Path $pack "Kuralmark") -DestinationPath $zipPath
        Write-Host "✓ Packaged dist/Kuralmark-$version-windows-x64.zip"
    }
}
finally {
    Pop-Location
}
