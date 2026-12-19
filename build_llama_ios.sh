#!/bin/bash
# Build llama.cpp for iOS (arm64) with mmap enabled
# This script runs on GitHub Actions macos-latest runner

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
BUILD_DIR="$PROJECT_ROOT/build/llama-ios"

echo "Building llama.cpp for iOS..."
echo "Project root: $PROJECT_ROOT"
echo "Build dir: $BUILD_DIR"

# Clone llama.cpp if not present
if [ ! -d "$PROJECT_ROOT/llama.cpp" ]; then
    echo "Cloning llama.cpp..."
    git clone https://github.com/ggerganov/llama.cpp.git "$PROJECT_ROOT/llama.cpp"
    cd "$PROJECT_ROOT/llama.cpp"
    # Pin to a known working version
    git checkout b4567  # or specific tag like b4567
else
    cd "$PROJECT_ROOT/llama.cpp"
    echo "Using existing llama.cpp checkout"
fi

# Create build directory
mkdir -p "$BUILD_DIR"
cd "$BUILD_DIR"

# Configure CMake for iOS
cmake -DCMAKE_SYSTEM_NAME=iOS \
      -DCMAKE_OSX_ARCHITECTURES=arm64 \
      -DCMAKE_OSX_DEPLOYMENT_TARGET=16.0 \
      -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_REQUIRED=NO \
      -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGN_IDENTITY="" \
      -DLLAMA_MMAP=ON \
      -DBUILD_SHARED_LIBS=OFF \
      -DCMAKE_BUILD_TYPE=Release \
      "$PROJECT_ROOT/llama.cpp"

# Build
cmake --build . --config Release -j$(sysctl -n hw.ncpu)

echo "llama.cpp iOS build complete"
echo "Static library: $BUILD_DIR/libllama.a"