cmake_minimum_required(VERSION 3.18)
project(SmolMaxxIpad LANGUAGES C CXX)

# Set iOS platform
set(CMAKE_SYSTEM_NAME iOS)
set(CMAKE_SYSTEM_PROCESSOR arm64)

# Use Xcode toolchain
set(CMAKE_OSX_DEPLOYMENT_TARGET 16.0)

# Find Xcode
find_package(Xcode REQUIRED)

# Add llama.cpp subdirectory (we'll include it as a library)
add_subdirectory(llama.cpp)

# Add our SwiftUI app
add_executable(SmolMaxxIpad
    Sources/SmolMaxxIpadApp.swift
    Sources/SmolMaxxIpad-BridgingHeader.h
    Sources/LlamaWrapper.mm
)

# Link llama.cpp library
target_link_libraries(SmolMaxxIpad
    llama
    Foundation
    UIKit
    CoreGraphics
    Quill
    SwiftUI
)

# Set iOS deployment
set_target_properties(SmolMaxxIpad PROPERTIES
    XCODE_ATTRIBUTE_CODE_SIGNING_REQUIRED = NO
    XCODE_ATTRIBUTE_CODE_SIGN_IDENTITY = ""
    XCODE_ATTRIBUTE_GENERATE_INFOPLIST = NO
    XCODE_ATTRIBUTE_PRODUCT_BUNDLE_IDENTIFIER = "com.smolmaxx.ipad"
)

# Enable mmap for llama.cpp (keep model weights on disk)
target_compile_definitions(llama
    PRIVATE
    LLAMA_MMAP=1
)