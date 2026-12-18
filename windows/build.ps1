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
