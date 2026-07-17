# Android-side build of the shared audio core (architecture spec §3 "android glue").
# Gradle's externalNativeBuild invokes this with the NDK toolchain, producing
# libsg_audio_core_ffi.so for each ABI. Gradle bundles it into the APK's jniLibs,
# so the Dart side can DynamicLibrary.open('libsg_audio_core_ffi.so').
#
# It compiles the SAME core sources used on the host (no copy) by reaching back
# to native/audio_core — the single source of truth that the numpy reference and
# the MSVC build both validate. Audio output uses miniaudio (AAudio/OpenSL ES).
cmake_minimum_required(VERSION 3.18)
project(sg_audio_core_ffi C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# cpp/ is 6 levels under the repo root: app/android/app/src/main/cpp
set(CORE "${CMAKE_CURRENT_SOURCE_DIR}/../../../../../../native/audio_core")

# shine MP3 encoder (LGPL) — same vendored source as the host build.
set(SHINE_DIR "${CORE}/third_party/shine/src/lib")
add_library(shine_mp3 STATIC
    "${SHINE_DIR}/bitstream.c" "${SHINE_DIR}/huffman.c" "${SHINE_DIR}/l3bitstream.c"
    "${SHINE_DIR}/l3loop.c" "${SHINE_DIR}/l3mdct.c" "${SHINE_DIR}/l3subband.c"
    "${SHINE_DIR}/layer3.c" "${SHINE_DIR}/reservoir.c" "${SHINE_DIR}/tables.c"
)
target_include_directories(shine_mp3 PUBLIC "${SHINE_DIR}")

# Steam Audio (Valve, Apache-2.0): real HRTF. Prebuilt libphonon.so per ABI lives
# in src/main/jniLibs/<abi>/ (gradle packages it into the APK); import it here for linking.
set(STEAMAUDIO_DIR "${CORE}/third_party/steamaudio")
add_library(phonon SHARED IMPORTED)
set_target_properties(phonon PROPERTIES IMPORTED_LOCATION
    "${CMAKE_CURRENT_SOURCE_DIR}/../jniLibs/${ANDROID_ABI}/libphonon.so")

add_library(sg_audio_core_ffi SHARED
    "${CORE}/src/Generators.cpp"
    "${CORE}/src/Spatializer.cpp"
    "${CORE}/src/Spatializer3D.cpp"
    "${CORE}/src/Reverb.cpp"
    "${CORE}/src/Element.cpp"
    "${CORE}/src/AudioCore.cpp"
    "${CORE}/src/PitchShifter.cpp"
    "${CORE}/src/Eq.cpp"
    "${CORE}/src/Soundscape.cpp"
    "${CORE}/src/VinylFx.cpp"
    "${CORE}/src/FilePlayer.cpp"
    "${CORE}/src/DriftEngine.cpp"
    "${CORE}/src/VoiceEngine.cpp"
    "${CORE}/src/HearEngine.cpp"
    "${CORE}/src/SceneEngine.cpp"
    "${CORE}/src/HrtfSpatializer.cpp"
    "${CORE}/src/Mp3Export.cpp"
    "${CORE}/src/capi.cpp"
    "${CORE}/src/AudioOutput.cpp"
    "${CORE}/src/miniaudio_impl.cpp"
)
target_include_directories(sg_audio_core_ffi PRIVATE
    "${CORE}/include"
    "${CORE}/third_party/miniaudio"
    "${CORE}/third_party/signalsmith-stretch"
    "${CORE}/third_party"
    "${SHINE_DIR}"
    "${STEAMAUDIO_DIR}/include"
)

# miniaudio on Android: logging + OpenSL ES (AAudio is loaded at runtime via dlopen).
find_library(log-lib log)
target_link_libraries(sg_audio_core_ffi ${log-lib} OpenSLES shine_mp3 phonon)
