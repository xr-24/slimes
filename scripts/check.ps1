param(
    [string]$RobloxDefinitions = '.tools/luau-lsp/roblox.d.luau'
)

$ErrorActionPreference = 'Stop'

function Find-ProjectTool([string]$Name, [string]$Directory) {
    $localTool = Join-Path ".tools/$Directory" "$Name.exe"
    if (Test-Path -LiteralPath $localTool -PathType Leaf) {
        return (Resolve-Path -LiteralPath $localTool).Path
    }
    $command = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $command) {
        throw "Missing $Name. See the tool versions and install paths in README.md."
    }
    return $command.Source
}

function Invoke-Checked([string]$Tool, [string[]]$Arguments) {
    & $Tool @Arguments
    if ($LASTEXITCODE -ne 0) {
        $toolName = Split-Path -Leaf $Tool
        throw "$toolName exited with code $LASTEXITCODE."
    }
}

Push-Location -LiteralPath (Split-Path -Parent $PSScriptRoot)
try {
    $luau = Find-ProjectTool 'luau' 'luau'
    $analyzer = Find-ProjectTool 'luau-analyze' 'luau'
    $languageServer = Find-ProjectTool 'luau-lsp' 'luau-lsp'
    $rojo = Find-ProjectTool 'rojo' 'rojo'
    if (-not (Test-Path -LiteralPath $RobloxDefinitions -PathType Leaf)) {
        throw "Missing Roblox API definitions at '$RobloxDefinitions'. See README.md."
    }

    $sources = Get-ChildItem -LiteralPath 'src/shared', 'tests' -Recurse -File -Filter '*.luau'
    Invoke-Checked $analyzer @($sources.FullName)
    Invoke-Checked $luau @('tests/Phase1.luau')
    Invoke-Checked $luau @('tests/Phase3.luau')
    Invoke-Checked $luau @('tests/Phase4.luau')
    Invoke-Checked $rojo @('sourcemap', '--output', 'sourcemap.json')
    Invoke-Checked $languageServer @(
        'analyze', '--flag:LuauSolverV2=true', '--platform', 'roblox',
        '--sourcemap', 'sourcemap.json', '--definitions', "@roblox=$RobloxDefinitions", 'src'
    )
    New-Item -ItemType Directory -Force -Path 'build' | Out-Null
    Invoke-Checked $rojo @('build', '--output', 'build/RelicArena.rbxlx')
}
finally {
    Pop-Location
}
