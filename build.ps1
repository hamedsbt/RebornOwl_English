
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

# ------------------------------------------------------------
# Process execution
# ------------------------------------------------------------

function Invoke-Checked {
    param(
        [Parameter(Mandatory)]
        [string]$Program,

        [Parameter()]
        [string[]]$Arguments = @(),

        [Parameter()]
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

    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $info

    $started = $false

    try {
        if (-not $process.Start()) {
            throw "无法启动构建命令：$Program"
        }

        $started = $true

        # Read output asynchronously to avoid pipe deadlocks.
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()

        # Send passwords through stdin.
        foreach ($password in $Passwords) {

            if ($null -eq $password) {
                throw '签名密码不能为空。'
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
            throw "构建命令超时：$Program"
        }

        $output = $stdout.GetAwaiter().GetResult()
        $errorOutput = $stderr.GetAwaiter().GetResult()

        if ($output) {
            Write-Host $output
        }

        if ($errorOutput) {
            Write-Host $errorOutput
        }

        if ($process.ExitCode -ne 0) {
            throw "构建命令失败（退出代码 $($process.ExitCode)）：$Program"
        }
    }
    finally {
        if ($started -and -not $process.HasExited) {
            try {
                $process.Kill($true)
            }
            catch {
                # Process may have exited during cleanup.
            }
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
        [System.IO.Compression.ZipArchive]$Archive,

        [string]$Path,

        [string]$Name
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "APK 输入文件不存在：$Path"
    }

    if ($Archive.GetEntry($Name)) {
        throw "APK 条目重复：$Name"
    }

    [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
        $Archive,
        $Path,
        $Name
    ) | Out-Null
}

# ------------------------------------------------------------
# Resolve paths
# ------------------------------------------------------------

$SdkRoot = (Resolve-Path -LiteralPath $SdkRoot).Path
$JdkRoot = (Resolve-Path -LiteralPath $JdkRoot).Path
$Keystore = (Resolve-Path -LiteralPath $Keystore).Path

$root = $PSScriptRoot

$tools = Join-Path $SdkRoot 'build-tools/36.1.0'

$platform = Join-Path $SdkRoot 'platforms/android-35/android.jar'

$java = Join-Path $JdkRoot 'bin/java.exe'
$javac = Join-Path $JdkRoot 'bin/javac.exe'

$xposed = Join-Path $root 'work/xposed-api.jar'
$modern = Join-Path $root 'work/libxposed-api-101.0.1.jar'

$aapt2 = Join-Path $tools 'aapt2.exe'
$d8jar = Join-Path $tools 'lib/d8.jar'
$apksigner = Join-Path $tools 'lib/apksigner.jar'
$zipalign = Join-Path $tools 'zipalign.exe'

# ------------------------------------------------------------
# Validate dependencies
# ------------------------------------------------------------

$requiredFiles = @(
    $platform
    $java
    $javac
    $xposed
    $modern
    $aapt2
    $d8jar
    $apksigner
    $zipalign
    (Join-Path $root 'src/AndroidManifest.xml')
    (Join-Path $root 'src/resources/META-INF/xposed/java_init.list')
    (Join-Path $root 'src/resources/META-INF/xposed/module.prop')
    (Join-Path $root 'src/resources/META-INF/xposed/scope.list')
)

foreach ($path in $requiredFiles) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "缺少构建依赖：$path"
    }
}

# ------------------------------------------------------------
# Signing credentials
# ------------------------------------------------------------

if (-not $KeyStorePassword) {
    $KeyStorePassword = Read-Host 'Keystore password' -AsSecureString
}

if (-not $KeyPassword) {
    $KeyPassword = Read-Host 'Private key password' -AsSecureString
}

# ------------------------------------------------------------
# Read Android manifest
# ------------------------------------------------------------

$manifestPath = Join-Path $root 'src/AndroidManifest.xml'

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

$usesSdk = $manifest.manifest.SelectSingleNode('uses-sdk')

$minSdk = 26

if ($null -ne $usesSdk) {
    $configuredMinSdk = $usesSdk.GetAttribute(
        'minSdkVersion',
        $androidNamespace
    )

    if ($configuredMinSdk) {
        $minSdk = [int]$configuredMinSdk
    }
}

if (-not $version) {
    $version = 'unknown'
}

if (-not $versionCode) {
    $versionCode = '0'
}

Write-Host ''
Write-Host '========================================'
Write-Host ' RebornOwl APK Build'
Write-Host '========================================'
Write-Host "Version     : $version"
Write-Host "Version Code: $versionCode"
Write-Host "Min SDK     : $minSdk"
Write-Host "SDK         : $SdkRoot"
Write-Host "JDK         : $JdkRoot"
Write-Host '========================================'
Write-Host ''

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
    $classes
    $dex
    $out
) -Force | Out-Null

$apkName = "owl-reborn-$version-code$versionCode.apk"

$apk = Join-Path $out $apkName

if (Test-Path -LiteralPath $apk) {
    throw "输出 APK 已存在，请先移走：$apk"
}

# ------------------------------------------------------------
# Step 1: Compile Android resources
# ------------------------------------------------------------

Write-Host '[1/7] Compiling Android resources...'

$resourceZip = Join-Path $build 'resources.zip'

Invoke-Checked `
    -Program $aapt2 `
    -Arguments @(
        'compile'
        '--dir'
        (Join-Path $root 'src/res')
        '--no-crunch'
        '-o'
        $resourceZip
    )

# ------------------------------------------------------------
# Step 2: Link Android resources and manifest
# ------------------------------------------------------------

Write-Host '[2/7] Linking Android resources...'

$baseApk = Join-Path $build 'base.apk'

Invoke-Checked `
    -Program $aapt2 `
    -Arguments @(
        'link'
        '--manifest'
        $manifestPath
        '-I'
        $platform
        '-o'
        $baseApk
        $resourceZip
    )

# ------------------------------------------------------------
# Step 3: Compile Java source files
# ------------------------------------------------------------

Write-Host '[3/7] Compiling Java sources...'

$sourceRoot = Join-Path $root 'src/src'

$sources = @(
    Get-ChildItem `
        -LiteralPath $sourceRoot `
        -Filter '*.java' `
        -Recurse |
        ForEach-Object { $_.FullName }
)

if ($sources.Count -eq 0) {
    throw '没有找到 Java 源文件。'
}

$javacArgs = @(
    '-encoding', 'UTF-8',
    '-source', '8',
    '-target', '8',
    '-Xlint:-options',
    '-classpath', "$platform;$modern;$xposed",
    '-d', $classes
) + $sources

Invoke-Checked `
    -Program $javac `
    -Arguments $javacArgs

# ------------------------------------------------------------
# Step 4: Convert Java classes into DEX
# ------------------------------------------------------------

Write-Host '[4/7] Converting Java classes to DEX...'

$classFiles = @(
    Get-ChildItem `
        -LiteralPath $classes `
        -Filter '*.class' `
        -Recurse |
        ForEach-Object { $_.FullName }
)

if ($classFiles.Count -eq 0) {
    throw 'Java 编译没有生成任何 class 文件。'
}

$d8Args = @(
    '-cp', "$tools/lib/d8.jar",
    'com.android.tools.r8.D8',
    '--min-api', $minSdk,
    '--output', $dex,
    '--lib', $platform,
    '--classpath', $modern,
    '--classpath', $xposed
) + $classFiles

Invoke-Checked `
    -Program $java `
    -Arguments $d8Args

$dexFile = Join-Path $dex 'classes.dex'

if (-not (Test-Path -LiteralPath $dexFile -PathType Leaf)) {
    throw 'D8 没有生成 classes.dex。'
}

# ------------------------------------------------------------
# Step 5: Package APK
# ------------------------------------------------------------

Write-Host '[5/7] Packaging APK...'

$archive = [System.IO.Compression.ZipFile]::Open(
    $baseApk,
    [System.IO.Compression.ZipArchiveMode]::Update
)

try {
    Add-ApkEntry `
        -Archive $archive `
        -Path $dexFile `
        -Name 'classes.dex'

    $xposedRoot = Join-Path $root 'src/resources/META-INF/xposed'

    foreach ($name in @(
        'java_init.list'
        'module.prop'
        'scope.list'
    )) {
        Add-ApkEntry `
            -Archive $archive `
            -Path (Join-Path $xposedRoot $name) `
            -Name "META-INF/xposed/$name"
    }
}
finally {
    $archive.Dispose()
}

# ------------------------------------------------------------
# Step 6: Align APK
# ------------------------------------------------------------

Write-Host '[6/7] Aligning APK...'

$alignedApk = Join-Path $build 'aligned.apk'

Invoke-Checked `
    -Program $zipalign `
    -Arguments @(
        '-p'
        '4'
        $baseApk
        $alignedApk
    )

# ------------------------------------------------------------
# Step 7: Sign and verify APK
# ------------------------------------------------------------

Write-Host '[7/7] Signing APK...'

Invoke-Checked `
    -Program $java `
    -Arguments @(
        '-jar'
        $apksigner
        'sign'
        '--ks'
        $Keystore
        '--ks-key-alias'
        $KeyAlias
        '--ks-pass'
        'stdin'
        '--key-pass'
        'stdin'
        '--v4-signing-enabled'
        'false'
        '--out'
        $apk
        $alignedApk
    ) `
    -Passwords @(
        $KeyStorePassword
        $KeyPassword
    )

Write-Host ''
Write-Host 'Verifying APK signature...'

Invoke-Checked `
    -Program $java `
    -Arguments @(
        '-jar'
        $apksigner
        'verify'
        '--verbose'
        '--print-certs'
        $apk
    )

Write-Host ''
Write-Host 'Verifying APK alignment...'

Invoke-Checked `
    -Program $zipalign `
    -Arguments @(
        '-c'
        '4'
        $apk
    )

# ------------------------------------------------------------
# Generate SHA256
# ------------------------------------------------------------

$hash = Get-FileHash `
    -LiteralPath $apk `
    -Algorithm SHA256

$checksumFile = "$apk.sha256"

"$($hash.Hash.ToLower())  $apkName" |
    Set-Content -LiteralPath $checksumFile -Encoding ASCII

# ------------------------------------------------------------
# Build summary
# ------------------------------------------------------------

Write-Host ''
Write-Host '========================================'
Write-Host ' BUILD SUCCESSFUL'
Write-Host '========================================'

Write-Host "APK       : $apk"
Write-Host "SHA256    : $($hash.Hash)"
Write-Host "Checksum  : $checksumFile"
Write-Host "Size      : $([math]::Round((Get-Item $apk).Length / 1MB, 2)) MB"

Write-Host '========================================'

