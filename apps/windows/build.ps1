# Builds build\Saylet-windows-setup.exe, and the app itself in build\windows.
# $env:VERSION: such as v1.2.3 (default: the one in Saylet.csproj).
# $env:LARGE: set it to offer the optional larger model for mixed Hindi and English. Not in releases until it has been
# tried with real speech. Needs CMake too.
# Needs Rust, Visual Studio's C++ tools, the .NET SDK, Git for Windows, and Inno Setup 6.
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$root = Resolve-Path "$here\..\.."
$out = "$root\build\windows"
function Run { $exe, $rest = $args; & $exe @rest; if ($LASTEXITCODE) { throw "$exe failed ($LASTEXITCODE)" } }
Set-Location $root
if (Test-Path $out) { Remove-Item -Recurse -Force $out }
New-Item -ItemType Directory -Force "$out\models", "$out\fonts" | Out-Null

# the C runtime goes into the DLL, so the app needs no Visual C++ package
$env:RUSTFLAGS = '-C target-feature=+crt-static'
$features = @(); $link = @()
if ($env:LARGE) {
  $large = "$root\target\x86_64-pc-windows-msvc\large"
  Run cmake -S engine\large -B $large -A x64 -DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded | Out-Null
  Run cmake --build $large --config Release --parallel --target saylet_large | Out-Null
  $features = '--features', 'large'
  $link = @(Get-ChildItem $large -Recurse -Filter *.lib | ForEach-Object { '-L', "native=$($_.DirectoryName)", '-l', "static=$($_.BaseName)" }) + '-l', 'advapi32'
}
Run cargo rustc -p saylet-core --release @features --target x86_64-pc-windows-msvc --crate-type cdylib '--' @link
Copy-Item target\x86_64-pc-windows-msvc\release\saylet_core.dll $out

$options = @(if ($env:VERSION) { "-p:Version=$($env:VERSION.TrimStart('v'))" }) # @(): one string alone would be taken apart
Run dotnet build "$here\Saylet.csproj" -c Release -v quiet -o "$root\build\dotnet" @options
Copy-Item build\dotnet\Saylet.exe, build\dotnet\Saylet.exe.config, LICENSE $out
Copy-Item "$here\fonts\*.ttf", assets\fonts\*OFL.txt "$out\fonts"

# the languages that are built in
Run "$env:ProgramFiles\Git\bin\bash.exe" scripts/fetch_models.sh 'en,hi'
$catalog = Get-Content core\src\catalog.rs
$files = @('silero_vad.onnx.gz', 'tinypar.tpar.gz', 'tinylid.bin.gz')
foreach ($l in 'en', 'hi') { $files += ($catalog | Select-String "^    \(`"$l`", `"[^`"]*`", `"(.*)`"\),").Matches[0].Groups[1].Value }
$files | Select-Object -Unique | ForEach-Object { Copy-Item "models\$_" "$out\models" }

$iscc = @("${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe", "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $iscc) { throw 'Inno Setup 6 is missing: https://jrsoftware.org/isdl.php' }
$version = (Get-Item "$out\Saylet.exe").VersionInfo.ProductVersion -replace '[+].*'
Run $iscc /Qp "/DVersion=$version" "$here\installer.iss"
Get-Item build\Saylet-windows-setup.exe
