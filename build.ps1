
#requires -Version 7.0

[CmdletBinding(PositionalBinding = $false)]
param(
    [Parameter(Mandatory)]
    [string]$SdkRoot,

    [Parameter(Mandatory)]
    [string]$JdkRoot,

    [Parameter(Mandatory)]
    [string]$Keystore,

    [string]$KeyAlias = 'owl',

    [System.Security.SecureString]$KeyStorePassword,

    [System.Security.SecureString]$KeyPassword
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$root = $PSScriptRoot

# ------------------------------------------------------------
# Process execution
# ------------------------------------------------------------

function Invoke-Checked {
    param(
        [Parameter(Mandatory)]
        [string]$Program,

        [string[]]$Arguments = @(),

        [System.Security.SecureString[]]$Passwords = @(),

        [int]$TimeoutSeconds = 600
    )

    Write-Host "`n> $Program" -ForegroundColor Cyan

    $info = [System.Diagnostics.ProcessStartInfo]::new($Program)

    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.RedirectStandardInput = $true

    foreach ($argument in $Arguments) {
        $info.ArgumentList.Add([string]$argument)
    }

    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $info

    try {
        if (-not $process.Start()) {
            throw "Could not start process: $Program"
        }

        # Read both output streams asynchronously to avoid deadlocks.
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()

        # apksigner consumes two lines:
        # 1. Keystore password
        # 2. Private key password
        foreach ($password in $Passwords) {
            if ($null -eq $password) {
                throw 'A required signing password is missing.'
            }

            $pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR(
                $password
            )

            try {
                $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR(
                    $pointer
                )

                $process.StandardInput.WriteLine($plain)
            }
            finally {
                $plain = $null

                [Runtime.InteropServices.Marshal]::ZeroFreeBSTR(
                    $pointer
                )
            }
        }

        $process.StandardInput.Close()

        if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
            $process.Kill($true)
            throw "Process timed out after $TimeoutSeconds seconds: $Program"
        }

        $outText = $stdout.GetAwaiter().GetResult()
        $errText = $stderr.GetAwaiter().GetResult()

        if ($outText) {
            Write-Host $outText
        }

        if ($errText) {
            Write-Host $errText
        }

        if ($process.ExitCode -ne 0) {
            throw "Process failed with exit code $($process.ExitCode): $Program"
        }
    }
    finally {
        if (-not $process.HasExited) {
            $process.Kill($true)
        }

        $process.Dispose()
    }
}

# ------------------------------------------------------------
# APK archive helpers
# ------------------------------------------------------------

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Add-ApkEntry {
    param(
        [Parameter(Mandatory)]
        [System.IO.Compression.ZipArchive]$Archive,

        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$Name
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Missing APK input file: $Path"
    }

    if ($Archive.GetEntry($Name)) {
        throw "Duplicate APK entry: $Name"
    }

    [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
        $Archive,
        $Path,
        $Name
    ) | Out-Null
}

# ------------------------------------------------------------
# Validate paths and tools
# ------------------------------------------------------------

$SdkRoot = (Resolve-Path -LiteralPath $SdkRoot).Path
$JdkRoot = (Resolve-Path -LiteralPath $JdkRoot).Path
$Keystore = (Resolve-Path -LiteralPath $Keystore).Path

if (-not (Test-Path $Keystore -PathType Leaf)) {
    throw "Keystore not found: $Keystore"
}

if ([string]::IsNullOrWhiteSpace($KeyAlias)) {
    throw 'Key alias cannot be empty.'
}

$tools = Join-Path $SdkRoot 'build-tools/36.1.0'

$platform = Join-Path $SdkRoot 'platforms/android-35/android.jar'

$java = Join-Path $JdkRoot 'bin/java.exe'
$javac = Join-Path $JdkRoot 'bin/javac.exe'

$xposed = Join-Path $root 'work/xposed-api.jar'
$modern = Join-Path $root 'work/libxposed-api-101.0.1.jar'

$requiredFiles = @(
    $platform,
    $java,
    $javac,
    $xposed,
    $modern,
    "$tools/aapt2.exe",
    "$tools/zipalign.exe",
    "$tools/lib/d8.jar",
    "$tools/lib/apksigner.jar"
)

foreach ($path in $requiredFiles) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Missing build dependency: $path"
    }
}

$manifestPath = Join-Path $root 'src/AndroidManifest.xml'
$resourcePath = Join-Path $root 'src/res'
$sourcePath = Join-Path $root 'src/src'
$metadataPath = Join-Path $root 'src/resources/META-INF/xposed'

foreach ($path in @(
    $manifestPath,
    $resourcePath,
    $sourcePath,
    $metadataPath
)) {
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Missing project input: $path"
    }
}

# ------------------------------------------------------------
# Signing passwords
# ------------------------------------------------------------

if ($null -eq $KeyStorePassword) {
    $KeyStorePassword = Read-Host 'Keystore password' -AsSecureString
}

if ($null -eq $KeyPassword) {
    $KeyPassword = Read-Host 'Private key password' -AsSecureString
}

# ------------------------------------------------------------
# Read Android manifest
# ------------------------------------------------------------

[xml]$manifest = Get-Content -LiteralPath $manifestPath -Raw

$androidNamespace = 'http://schemas.android.com/apk/res/android'

$version = $manifest.manifest.GetAttribute(
    'versionName',
    $androidNamespace
)

$versionCode = $manifest.manifest.GetAttribute(
    'versionCode',
    $androidNamespace
)

$minSdk = $manifest.manifest.'uses-sdk'.GetAttribute(
    'minSdkVersion',
    $androidNamespace
)

if ([string]::IsNullOrWhiteSpace($version)) {
    throw 'AndroidManifest.xml has no versionName.'
}

if ([string]::IsNullOrWhiteSpace($versionCode)) {
    throw 'AndroidManifest.xml has no versionCode.'
}

if ([string]::IsNullOrWhiteSpace($minSdk)) {
    throw 'AndroidManifest.xml has no minSdkVersion.'
}

Write-Host "`n========================================"
Write-Host " RebornOwl APK Build"
Write-Host " Version: $version"
Write-Host " Version code: $versionCode"
Write-Host " Minimum SDK: $minSdk"
Write-Host "========================================`n"

# ------------------------------------------------------------
# Prepare build directories
# ------------------------------------------------------------

$build = Join-Path $root (
    'work/build-' + [guid]::NewGuid().ToString('N')
)

$classes = Join-Path $build 'classes'
$dex = Join-Path $build 'dex'

$out = Join-Path $root 'out'

New-Item -ItemType Directory -Path @(
    $classes,
    $dex,
    $out
) -Force | Out-Null

$apkName = "owl-reborn-$version-$versionCode.apk"
$apk = Join-Path $out $apkName

if (Test-Path -LiteralPath $apk) {
    throw "Output APK already exists: $apk"
}

try {

    # --------------------------------------------------------
    # 1. Compile Android resources
    # --------------------------------------------------------

    Write-Host "`n[1/7] Compiling Android resources..." -ForegroundColor Green

    Invoke-Checked -Program "$tools/aapt2.exe" -Arguments @(
        'compile',
        '--dir', $resourcePath,
        '--no-crunch',
        '-o', "$build/resources.zip"
    )

    # --------------------------------------------------------
    # 2. Link Android resources
    # --------------------------------------------------------

    Write-Host "`n[2/7] Linking Android resources..." -ForegroundColor Green

    Invoke-Checked -Program "$tools/aapt2.exe" -Arguments @(
        'link',
        '--manifest', $manifestPath,
        '-I', $platform,
        '-o', "$build/base.apk",
        "$build/resources.zip"
    )

    # --------------------------------------------------------
    # 3. Compile Java sources
    # --------------------------------------------------------

    Write-Host "`n[3/7] Compiling Java sources..." -ForegroundColor Green

    $sources = @(
        Get-ChildItem -LiteralPath $sourcePath `
            -Filter '*.java' -Recurse |
            ForEach-Object FullName
    )

    if ($sources.Count -eq 0) {
        throw 'No Java source files found.'
    }

    Invoke-Checked -Program $javac -Arguments @(
        '-encoding', 'UTF-8',
        '-source', '8',
        '-target', '8',
        '-Xlint:-options',
        '-classpath', "$platform;$modern;$xposed",
        '-d', $classes
    ) + $sources

    # --------------------------------------------------------
    # 4. Generate DEX
    # --------------------------------------------------------

    Write-Host "`n[4/7] Generating DEX..." -ForegroundColor Green

    $classFiles = @(
        Get-ChildItem -LiteralPath $classes `
            -Filter '*.class' -Recurse |
            ForEach-Object FullName
    )

    if ($classFiles.Count -eq 0) {
        throw 'Java compilation produced no class files.'
    }

    Invoke-Checked -Program $java -Arguments @(
        '-cp', "$tools/lib/d8.jar",
        'com.android.tools.r8.D8',
        '--min-api', $minSdk,
        '--output', $dex,
        '--lib', $platform,
        '--classpath', $modern,
        '--classpath', $xposed
    ) + $classFiles

    $classesDex = Join-Path $dex 'classes.dex'

    if (-not (Test-Path -LiteralPath $classesDex)) {
        throw 'D8 did not generate classes.dex.'
    }

    # --------------------------------------------------------
    # 5. Package LSPosed module metadata
    # --------------------------------------------------------

    Write-Host "`n[5/7] Packaging LSPosed metadata..." -ForegroundColor Green

    $archive = [System.IO.Compression.ZipFile]::Open(
        "$build/base.apk",
        [System.IO.Compression.ZipArchiveMode]::Update
    )

    try {
        Add-ApkEntry -Archive $archive `
            -Path $classesDex `
            -Name 'classes.dex'

        foreach ($name in @(
            'java_init.list',
            'module.prop',
            'scope.list'
        )) {
            Add-ApkEntry -Archive $archive `
                -Path (Join-Path $metadataPath $name) `
                -Name "META-INF/xposed/$name"
        }
    }
    finally {
        $archive.Dispose()
    }

    # --------------------------------------------------------
    # 6. Align APK
    # --------------------------------------------------------

    Write-Host "`n[6/7] Aligning APK..." -ForegroundColor Green

    Invoke-Checked -Program "$tools/zipalign.exe" -Arguments @(
        '-p',
        '4',
        "$build/base.apk",
        "$build/aligned.apk"
    )

    # --------------------------------------------------------
    # 7. Sign APK
    # --------------------------------------------------------

    Write-Host "`n[7/7] Signing APK..." -ForegroundColor Green

    Invoke-Checked -Program $java -Arguments @(
        '-jar', "$tools/lib/apksigner.jar",
        'sign',
        '--ks', $Keystore,
        '--ks-key-alias', $KeyAlias,
        '--ks-pass', 'stdin',
        '--key-pass', 'stdin',
        '--v4-signing-enabled', 'false',
        '--out', $apk,
        "$build/aligned.apk"
    ) -Passwords @(
        $KeyStorePassword,
        $KeyPassword
    )

    # --------------------------------------------------------
    # Verify signature
    # --------------------------------------------------------

    Write-Host "`nVerifying APK signature..." -ForegroundColor Green

    Invoke-Checked -Program $java -Arguments @(
        '-jar', "$tools/lib/apksigner.jar",
        'verify',
        '--verbose',
        '--print-certs',
        $apk
    )

    # --------------------------------------------------------
    # Verify alignment
    # --------------------------------------------------------

    Write-Host "`nVerifying APK alignment..." -ForegroundColor Green

    Invoke-Checked -Program "$tools/zipalign.exe" -Arguments @(
        '-c',
        '4',
        $apk
    )

    # --------------------------------------------------------
    # Calculate SHA-256
    # --------------------------------------------------------

    $hash = (
        Get-FileHash -LiteralPath $apk -Algorithm SHA256
    ).Hash.ToLowerInvariant()

    Write-Host "`n========================================" -ForegroundColor Green
    Write-Host " BUILD SUCCESSFUL" -ForegroundColor Green
    Write-Host " APK: $apk"
    Write-Host " SHA256: $hash"
    Write-Host "========================================`n" -ForegroundColor Green

}
finally {

    # Remove temporary compilation files.
    if (Test-Path -LiteralPath $build) {
        Remove-Item -LiteralPath $build -Recurse -Force
    }

}
