#requires -Version 7.0

[CmdletBinding(PositionalBinding = $false)]
param(
    [Parameter(Mandatory)]
    [string]$SdkRoot,

    [Parameter(Mandatory)]
    [string]$JdkRoot,

    [Parameter(Mandatory)]
    [string]$Keystore,

    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string]$KeyAlias,

    [Parameter(Mandatory)]
    [System.Security.SecureString]$KeyStorePassword,

    [Parameter(Mandatory)]
    [System.Security.SecureString]$KeyPassword
)

$ErrorActionPreference = 'Stop'

function Invoke-Checked {
    param(
        [Parameter(Mandatory)]
        [string]$Program,

        [Parameter(Mandatory)]
        [string[]]$Arguments,

        [System.Security.SecureString[]]$Passwords = @()
    )

    $info = [System.Diagnostics.ProcessStartInfo]::new($Program)

    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.RedirectStandardInput = $true

    foreach ($argument in $Arguments) {
        $info.ArgumentList.Add($argument)
    }

    $process = [System.Diagnostics.Process]::Start($info)

    try {
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()

        foreach ($password in $Passwords) {
            if ($null -eq $password) {
                throw 'Signing password is missing.'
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

        if (-not $process.WaitForExit(120000)) {
            $process.Kill($true)
            throw "Build command timed out: $Program"
        }

        $output = $stdout.GetAwaiter().GetResult()
        $errors = $stderr.GetAwaiter().GetResult()

        if ($output) {
            Write-Host $output
        }

        if ($errors) {
            Write-Host $errors
        }

        if ($process.ExitCode -ne 0) {
            throw "Build command failed ($($process.ExitCode)): $Program"
        }
    }
    finally {
        if (-not $process.HasExited) {
            $process.Kill($true)
        }

        $process.Dispose()
    }
}

function Add-ApkEntry {
    param(
        [Parameter(Mandatory)]
        [IO.Compression.ZipArchive]$Archive,

        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$Name
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Missing APK entry source: $Path"
    }

    if ($Archive.GetEntry($Name)) {
        throw "Duplicate APK entry: $Name"
    }

    [IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
        $Archive,
        $Path,
        $Name
    ) | Out-Null
}

# ------------------------------------------------------------
# Validate paths and signing configuration
# ------------------------------------------------------------

$SdkRoot = (Resolve-Path -LiteralPath $SdkRoot).Path
$JdkRoot = (Resolve-Path -LiteralPath $JdkRoot).Path
$Keystore = (Resolve-Path -LiteralPath $Keystore).Path

if (-not $KeyStorePassword -or -not $KeyPassword) {
    throw 'Signing passwords must be supplied. Interactive signing is disabled.'
}

if ([string]::IsNullOrWhiteSpace($KeyAlias)) {
    throw 'Signing key alias is missing.'
}

$tools = Join-Path $SdkRoot 'build-tools/36.1.0'

$platform = Join-Path $SdkRoot 'platforms/android-35/android.jar'

$java = Join-Path $JdkRoot 'bin/java.exe'

$javac = Join-Path $JdkRoot 'bin/javac.exe'

$xposed = Join-Path $PSScriptRoot 'work/xposed-api.jar'

$modern = Join-Path $PSScriptRoot 'work/libxposed-api-101.0.1.jar'

$requiredFiles = @(
    $platform
    $java
    $javac
    $xposed
    $modern
    "$tools/aapt2.exe"
    "$tools/zipalign.exe"
    "$tools/lib/d8.jar"
    "$tools/lib/apksigner.jar"
)

foreach ($path in $requiredFiles) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Missing build dependency: $path"
    }
}

# ------------------------------------------------------------
# Prepare build directories
# ------------------------------------------------------------

$build = Join-Path $PSScriptRoot (
    'work/build-' + [guid]::NewGuid().ToString('N')
)

$classes = Join-Path $build 'classes'

$dex = Join-Path $build 'dex'

$out = Join-Path $PSScriptRoot 'out'

New-Item -ItemType Directory -Path $classes, $dex, $out -Force |
    Out-Null

try {

    # --------------------------------------------------------
    # Read Android manifest
    # --------------------------------------------------------

    [xml]$manifest = Get-Content -LiteralPath (
        Join-Path $PSScriptRoot 'src/AndroidManifest.xml'
    )

    $androidNs = 'http://schemas.android.com/apk/res/android'

    $version = $manifest.manifest.GetAttribute(
        'versionName',
        $androidNs
    )

    $versionCode = $manifest.manifest.GetAttribute(
        'versionCode',
        $androidNs
    )

    $minSdk = $manifest.manifest.'uses-sdk'.GetAttribute(
        'minSdkVersion',
        $androidNs
    )

    if (
        [string]::IsNullOrWhiteSpace($version) -or
        [string]::IsNullOrWhiteSpace($versionCode) -or
        [string]::IsNullOrWhiteSpace($minSdk)
    ) {
        throw 'Invalid AndroidManifest.xml version or SDK configuration.'
    }

    $apk = Join-Path $out "owl-reborn-$version-code$versionCode`_English.apk"

    if (Test-Path -LiteralPath $apk) {
        Remove-Item -LiteralPath $apk -Force
    }

    # --------------------------------------------------------
    # Compile Android resources
    # --------------------------------------------------------

    Invoke-Checked "$tools/aapt2.exe" @(
        'compile'
        '--dir'
        "$PSScriptRoot/src/res"
        '--no-crunch'
        '-o'
        "$build/resources.zip"
    )

    # --------------------------------------------------------
    # Link Android resources
    # --------------------------------------------------------

    Invoke-Checked "$tools/aapt2.exe" @(
        'link'
        '--manifest'
        "$PSScriptRoot/src/AndroidManifest.xml"
        '-I'
        $platform
        '-o'
        "$build/base.apk"
        "$build/resources.zip"
    )

    # --------------------------------------------------------
    # Compile Java sources
    # --------------------------------------------------------

    $sources = @(
        Get-ChildItem `
            -LiteralPath "$PSScriptRoot/src/src" `
            -Filter '*.java' `
            -Recurse |
            ForEach-Object FullName
    )

    if ($sources.Count -eq 0) {
        throw 'No Java source files found.'
    }

    Invoke-Checked $javac (
        @(
            '-encoding'
            'UTF-8'
            '-source'
            '8'
            '-target'
            '8'
            '-Xlint:-options'
            '-classpath'
            "$platform;$modern;$xposed"
            '-d'
            $classes
        ) + $sources
    )

    # --------------------------------------------------------
    # Convert Java classes to DEX
    # --------------------------------------------------------

    $classFiles = @(
        Get-ChildItem `
            -LiteralPath $classes `
            -Filter '*.class' `
            -Recurse |
            ForEach-Object FullName
    )

    if ($classFiles.Count -eq 0) {
        throw 'Java compilation produced no class files.'
    }

    Invoke-Checked $java (
        @(
            '-cp'
            "$tools/lib/d8.jar"
            'com.android.tools.r8.D8'
            '--min-api'
            $minSdk
            '--output'
            $dex
            '--lib'
            $platform
            '--classpath'
            $modern
            '--classpath'
            $xposed
        ) + $classFiles
    )

    # --------------------------------------------------------
    # Insert DEX and LSPosed metadata
    # --------------------------------------------------------

    $archive = [IO.Compression.ZipFile]::Open(
        "$build/base.apk",
        [IO.Compression.ZipArchiveMode]::Update
    )

    try {
        Add-ApkEntry $archive "$dex/classes.dex" 'classes.dex'

        foreach ($name in @(
            'java_init.list'
            'module.prop'
            'scope.list'
        )) {
            Add-ApkEntry `
                $archive `
                "$PSScriptRoot/src/resources/META-INF/xposed/$name" `
                "META-INF/xposed/$name"
        }
    }
    finally {
        $archive.Dispose()
    }

    # --------------------------------------------------------
    # ZIP alignment
    # --------------------------------------------------------

    Invoke-Checked "$tools/zipalign.exe" @(
        '-p'
        '4'
        "$build/base.apk"
        "$build/aligned.apk"
    )

    # --------------------------------------------------------
    # Sign APK using separate GitHub secrets
    # --------------------------------------------------------

    Invoke-Checked $java @(
        '-jar'
        "$tools/lib/apksigner.jar"
        'sign'
        '--ks'
        $Keystore
        '--ks-key-alias'
        $KeyAlias
        '--ks-pass'
        'stdin'
        '--key-pass'
        'stdin'
        '--v1-signing-enabled'
        'true'
        '--v2-signing-enabled'
        'true'
        '--v3-signing-enabled'
        'true'
        '--v4-signing-enabled'
        'false'
        '--out'
        $apk
        "$build/aligned.apk"
    ) @(
        $KeyStorePassword
        $KeyPassword
    )

    # --------------------------------------------------------
    # Verify APK signature
    # --------------------------------------------------------

    Invoke-Checked $java @(
        '-jar'
        "$tools/lib/apksigner.jar"
        'verify'
        '--verbose'
        '--print-certs'
        $apk
    )

    # --------------------------------------------------------
    # Verify ZIP alignment
    # --------------------------------------------------------

    Invoke-Checked "$tools/zipalign.exe" @(
        '-c'
        '4'
        $apk
    )

    # --------------------------------------------------------
    # Generate SHA256
    # --------------------------------------------------------

    $hash = Get-FileHash `
        -LiteralPath $apk `
        -Algorithm SHA256

    Write-Host "APK: $apk"
    Write-Host "SHA256: $($hash.Hash)"

    Write-Host 'BUILD_SUCCESS'
}
finally {
    if (Test-Path -LiteralPath $build) {
        Remove-Item -LiteralPath $build -Recurse -Force
    }
}
