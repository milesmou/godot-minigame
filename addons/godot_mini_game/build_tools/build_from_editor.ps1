$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$jobDir, $tag, $emsdkVersion, $editorCommit, $sourceCommit = $args[0..4]
$options = @($args | Select-Object -Skip 5)
$log = Join-Path $jobDir 'build.log'

try {
    $cache = Join-Path $env:LOCALAPPDATA 'godot_mini_game/native-build'
    $architecture = $env:PROCESSOR_ARCHITEW6432
    if (-not $architecture) { $architecture = $env:PROCESSOR_ARCHITECTURE }
    switch ($architecture) {
        'AMD64' {
            $wheel = 'https://files.pythonhosted.org/packages/08/a0/ab5b1850197bf407d095361b214352e40805441791fed35b891621cb1562/uv-0.9.17-py3-none-win_amd64.whl'
            $sha256 = '22fcc26755abebdf366becc529b2872a831ce8bb14b36b6a80d443a1d7f84d3b'
        }
        'ARM64' {
            $wheel = 'https://files.pythonhosted.org/packages/37/ef/813cfedda3c8e49d8b59a41c14fcc652174facfd7a1caf9fee162b40ccbd/uv-0.9.17-py3-none-win_arm64.whl'
            $sha256 = '6761076b27a763d0ede2f5e72455d2a46968ff334badf8312bb35988c5254831'
        }
        default { throw "Unsupported Windows architecture: $architecture" }
    }
    $uv = Join-Path $cache "uv-0.9.17-$architecture.exe"
    if (-not (Test-Path -LiteralPath $uv)) {
        'Downloading the Windows Python toolchain manager...' | Set-Content -LiteralPath $log -Encoding utf8
        $archive = Join-Path $jobDir 'uv.whl'
        Invoke-WebRequest -UseBasicParsing -Uri $wheel -OutFile $archive -TimeoutSec 120
        if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $sha256) {
            throw 'The uv download did not match its SHA-256 checksum.'
        }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $zip = [IO.Compression.ZipFile]::OpenRead($archive)
        try {
            $unpacked = Join-Path $jobDir 'uv.exe'
            [IO.Compression.ZipFileExtensions]::ExtractToFile(
                $zip.GetEntry('uv-0.9.17.data/scripts/uv.exe'), $unpacked, $true)
            New-Item -ItemType Directory -Force -Path $cache | Out-Null
            [IO.File]::Move($unpacked, $uv)
        } catch [IO.IOException] {
            if (-not (Test-Path -LiteralPath $uv)) { throw }
        } finally {
            $zip.Dispose()
        }
    }

    'Preparing isolated Python, SCons and Zstandard...' | Add-Content -LiteralPath $log -Encoding utf8
    $env:UV_CACHE_DIR = Join-Path $cache 'uv-cache'
    $env:UV_PYTHON_INSTALL_DIR = Join-Path $cache 'python'
    $env:PYTHONUNBUFFERED = '1'
    $env:PYTHONIOENCODING = 'utf-8'
    $env:UV_NO_PROGRESS = '1'
    # Windows PowerShell reports native stderr as error records.
    $ErrorActionPreference = 'Continue'
    & $uv --no-config run --no-project --managed-python --python 3.12.12 --with 'scons==4.9.1' --with 'zstandard==0.25.0' python -u (Join-Path $PSScriptRoot 'build_wasm_template.py') $cache $jobDir $tag $emsdkVersion $editorCommit $sourceCommit @options 2>&1 |
        ForEach-Object { "$_" | Add-Content -LiteralPath $log -Encoding utf8 }
    exit $LASTEXITCODE
} catch {
    "$_" | Add-Content -LiteralPath $log -Encoding utf8
    exit 1
}
