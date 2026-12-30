# The compiler flags -Cpu and -Pgo of build-release.ps1 come to. Runs with Windows PowerShell or PowerShell 7,
# also on Linux. No Cargo, DXC, pnpm or network required: they are stand-ins here, and nothing is compiled.
$ErrorActionPreference = 'Stop'
$fixture = Join-Path ([IO.Path]::GetTempPath()) ('tequila-flags-' + [guid]::NewGuid().ToString('N'))
$packager = Join-Path $fixture 'scripts/build-release.ps1'
$target = Join-Path $fixture 'target'
$triple = 'x86_64-pc-windows-msvc'
$separator = [string][char]0x1F
$recorded = New-Object System.Collections.Generic.List[object]
$dxc = $env:DXC

function Set-FixtureFile([string]$Name, [string]$Content) {
    $path = Join-Path $fixture $Name
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
    [IO.File]::WriteAllText($path, $Content)
}

function git { $global:LASTEXITCODE = 0; if ($args -contains 'rev-parse') { 'a' * 40 } }
function pnpm { $global:LASTEXITCODE = 0 }
function pnpm.cmd { $global:LASTEXITCODE = 0 }
function rustc { $global:LASTEXITCODE = 0; Join-Path $fixture 'sysroot' }
function Get-FileHash { [pscustomobject]@{ Hash = '70A6D47D335B4A15180544C01A35B84474522A369DC582D85FE057313A3AEAA0' } }
function cargo {
    $global:LASTEXITCODE = 0
    $package = if ($args -contains '-p') { $args[[array]::IndexOf($args, '-p') + 1] } else { 'launcher' }
    $recorded.Add([pscustomobject]@{ Package = $package; Flags = $env:CARGO_ENCODED_RUSTFLAGS -split $separator })
    if ($package -eq 'tequila-game') {
        foreach ($name in 'tequila_native.dll', 'tequila-native.exe') { Set-FixtureFile "target/native/$triple/release/$name" 'x' }
    }
}

# Nothing is compiled, so a build that reaches the check of tequila.exe has given Cargo all its flags.
function Get-Flags([hashtable]$Options) {
    $recorded.Clear()
    try { & $packager -TargetDir $target -SkipInstaller -AllowDirty @Options 3>$null 6>$null } catch {
        if ($_.Exception.Message -notmatch 'tequila\.exe') { throw }
    }
    if ($recorded.Count -ne 4) { throw "Expected four Cargo builds, saw $($recorded.Count)." }
    $recorded.ToArray()
}

function Assert-Flag($Builds, [string]$Package, [string]$Pattern, [bool]$Present = $true) {
    foreach ($build in @($Builds | Where-Object Package -EQ $Package)) {
        if ([bool]($build.Flags -match $Pattern) -ne $Present) {
            throw "$Package, '$Pattern' expected $Present, in: $($build.Flags -join ' ')"
        }
    }
}

function Assert-Failure([hashtable]$Options, [string]$Pattern) {
    try { & $packager -TargetDir $target -SkipInstaller -AllowDirty @Options 3>$null 6>$null } catch {
        if ($_.Exception.Message -notmatch $Pattern) { throw }
        return
    }
    throw "Expected a failure with '$Pattern'."
}

try {
    Set-FixtureFile 'scripts/build-release.ps1' ([IO.File]::ReadAllText((Join-Path $PSScriptRoot '../build-release.ps1')))
    foreach ($file in 'Cargo.toml', 'native/crates/tequila-overlay/Cargo.toml', 'launcher/src-tauri/Cargo.toml') {
        Set-FixtureFile $file "[package]`nname = `"tequila-launcher`"`nversion = `"1.2.3`""
    }
    Set-FixtureFile 'launcher/src-tauri/Cargo.lock' "version = 4`n[[package]]`nname = `"tequila-launcher`"`nversion = `"1.2.3`""
    foreach ($file in 'launcher/package.json', 'launcher/src-tauri/tauri.conf.json') { Set-FixtureFile $file '{"version":"1.2.3"}' }
    Set-FixtureFile 'CHANGELOG.md' '## 1.2.3 - Example'
    foreach ($file in 'D3D12/D3D12Core.dll', 'D3D12/LICENSE.txt') { Set-FixtureFile $file 'fixture' }
    # (any program that starts and answers -help)
    $env:DXC = (Get-Process -Id $PID).Path

    # What is published stays as it was.
    $builds = Get-Flags @{}
    foreach ($package in 'tequila-game', 'larp') {
        Assert-Flag $builds $package '^target-cpu=x86-64-v3$'
        Assert-Flag $builds $package '^profile-' $false
    }
    Assert-Flag $builds 'launcher' '^target-cpu=' $false

    $builds = Get-Flags @{ Cpu = 'znver3' }
    foreach ($package in 'tequila-game', 'larp') { Assert-Flag $builds $package '^target-cpu=znver3$' }
    # The launcher checks the processor before the programs start, so it has to run on every one.
    Assert-Flag $builds 'launcher' '^target-cpu=' $false

    Assert-Failure @{ Pgo = 'train' } 'rustup component add llvm-tools'
    Set-FixtureFile "sysroot/lib/rustlib/$triple/bin/llvm-profdata.exe" 'fixture'
    Assert-Failure @{ Pgo = 'use' } 'No training build'

    $builds = Get-Flags @{ Pgo = 'train'; Cpu = 'znver3' }
    Assert-Flag $builds 'tequila-game' '^profile-generate=.*pgo.*native$'
    Assert-Flag $builds 'larp' '^profile-generate=.*pgo.*classic$'
    Assert-Flag $builds 'launcher' '^profile-' $false

    Assert-Failure @{ Pgo = 'use'; Cpu = 'znver3' } 'has not been played'
    Assert-Failure @{ Pgo = 'use' } 'had -Lto fat -Cpu znver3'
    Assert-Failure @{ Pgo = 'use'; Cpu = 'znver3'; Lto = 'thin' } 'had -Lto fat -Cpu znver3'
    Assert-Failure @{ SkipBuild = $true; Cpu = 'znver3' } 'no effect with -SkipBuild'
    Write-Host 'Build flag checks passed.'
} finally {
    $env:DXC = $dxc
    if (Test-Path -LiteralPath $fixture) { Remove-Item -LiteralPath $fixture -Recurse -Force }
}
