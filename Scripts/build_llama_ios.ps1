# Build llama.cpp for iOS (arm64) with mmap enabled
# This script creates the necessary build configuration

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$projectRoot = Split-Path -Parent $scriptDir
$buildDir = Join-Path $projectRoot "build\llama-ios"

Write-Host "Building llama.cpp for iOS..."
Write-Host "Project root: $projectRoot"
Write-Host "Build dir: $buildDir"

# Clone llama.cpp if not present
if (-not (Test-Path -Path (Join-Path $projectRoot "llama.cpp"))) {
    Write-Host "Cloning llama.cpp..."
    git clone https://github.com/ggerganov/llama.cpp.git (Join-Path $projectRoot "llama.cpp")
    Set-Location (Join-Path $projectRoot "llama.cpp")
    git checkout b4567  # Pin to a known working version
} else {
    Set-Location (Join-Path $projectRoot "llama.cpp")
    Write-Host "Using existing llama.cpp checkout"
}

# Create build directory
New-Item -ItemType Directory -Force -Path $buildDir | Out-Null
Set-Location $buildDir

# Configure CMake for iOS
Write-Host "Configuring CMake..."
$cmakeArgs = @(
    "-DCMAKE_SYSTEM_NAME=iOS",
    "-DCMAKE_OSX_ARCHITECTURES=arm64",
    "-DCMAKE_OSX_DEPLOYMENT_TARGET=16.0",
    "-DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_REQUIRED=NO",
    "-DCMAKE_XCODE_ATTRIBUTE_CODE_SIGN_IDENTITY="",
    "-DLLAMA_MMAP=ON",
    "-DBUILD_SHARED_LIBS=OFF",
    "-DCMAKE_BUILD_TYPE=Release",
    (Join-Path $projectRoot "llama.cpp")
)

cmake @cmakeArgs
if ($LASTEXITCODE -ne 0) {
    Write-Error "CMake configuration failed"
    exit 1
}

# Build
Write-Host "Building..."
cmake --build . --config Release -j$(sysctl -n hw.ncpu)
if ($LASTEXITCODE -ne 0) {
    Write-Error "Build failed"
    exit 1
}

Write-Host "llama.cpp iOS build complete"
Write-Host "Static library: $buildDir\libllama.a"