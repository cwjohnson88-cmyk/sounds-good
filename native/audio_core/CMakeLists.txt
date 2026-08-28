cmake_minimum_required(VERSION 3.16)
project(sg_audio_core LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

set(MINIAUDIO_DIR "${CMAKE_CURRENT_SOURCE_DIR}/third_party/miniaudio")

# Pure DSP core (no platform/audio dependencies) — the part validated by the
# numpy reference and the WAV parity test.
add_library(sg_audio_core STATIC
    src/Generators.cpp
    src/Spatializer.cpp
    src/Spatializer3D.cpp
    src/Reverb.cpp
    src/Element.cpp
    src/AudioCore.cpp
    src/PitchShifter.cpp
    src/Eq.cpp
    src/Soundscape.cpp
    src/VinylFx.cpp
)
target_include_directories(sg_audio_core PUBLIC ${CMAKE_CURRENT_SOURCE_DIR}/include)
# Signalsmith Stretch (MIT) + its signalsmith-linear dependency, for PitchShifter.
target_include_directories(sg_audio_core PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}/third_party/signalsmith-stretch
    ${CMAKE_CURRENT_SOURCE_DIR}/third_party)

# shine: small, dependency-free MP3 encoder (LGPL) for exporting mixes to MP3.
set(SHINE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/third_party/shine/src/lib")
add_library(shine_mp3 STATIC
    ${SHINE_DIR}/bitstream.c ${SHINE_DIR}/huffman.c ${SHINE_DIR}/l3bitstream.c
    ${SHINE_DIR}/l3loop.c ${SHINE_DIR}/l3mdct.c ${SHINE_DIR}/l3subband.c
    ${SHINE_DIR}/layer3.c ${SHINE_DIR}/reservoir.c ${SHINE_DIR}/tables.c
)
target_include_directories(shine_mp3 PUBLIC ${SHINE_DIR})
if(MSVC)
    # shine uses GCC's __attribute__((unused)); neutralize it via a forced-include shim.
    target_compile_options(shine_mp3 PRIVATE /FI${CMAKE_CURRENT_SOURCE_DIR}/third_party/shine_msvc_shim.h)
endif()

# Steam Audio (Valve, Apache-2.0): real HRTF binaural rendering. Prebuilt libs.
set(STEAMAUDIO_DIR "${CMAKE_CURRENT_SOURCE_DIR}/third_party/steamaudio")

# Shared library for Dart FFI: C ABI + real-time audio output (miniaudio).
add_library(sg_audio_core_ffi SHARED
    src/capi.cpp
    src/AudioOutput.cpp
    src/FilePlayer.cpp
    src/DriftEngine.cpp
    src/VoiceEngine.cpp
    src/HearEngine.cpp
    src/SceneEngine.cpp
    src/HrtfSpatializer.cpp
    src/Mp3Export.cpp
    src/miniaudio_impl.cpp
)
target_link_libraries(sg_audio_core_ffi PRIVATE sg_audio_core shine_mp3)
target_include_directories(sg_audio_core_ffi
    PUBLIC  ${CMAKE_CURRENT_SOURCE_DIR}/include
    PRIVATE ${MINIAUDIO_DIR} ${SHINE_DIR} ${STEAMAUDIO_DIR}/include)

# Link Steam Audio + place phonon.dll next to the build output so the test exes
# (and any local run) can load it. (Windows host build.)
if(WIN32)
    target_link_libraries(sg_audio_core_ffi PRIVATE "${STEAMAUDIO_DIR}/lib/windows-x64/phonon.lib")
    add_custom_command(TARGET sg_audio_core_ffi POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "${STEAMAUDIO_DIR}/lib/windows-x64/phonon.dll" "$<TARGET_FILE_DIR:sg_audio_core_ffi>")
endif()

# miniaudio platform link requirements.
if(UNIX AND NOT APPLE AND NOT ANDROID)
    find_package(Threads REQUIRED)
    target_link_libraries(sg_audio_core_ffi PRIVATE Threads::Threads ${CMAKE_DL_LIBS} m)
endif()
# Windows + macOS need no explicit libs (miniaudio uses runtime linking / frameworks).

# Native smoke test: renders proof WAVs (DSP only, no audio device).
add_executable(render_wav tests/render_wav.cpp)
target_link_libraries(render_wav PRIVATE sg_audio_core)
add_custom_command(TARGET render_wav PRE_BUILD
    COMMAND ${CMAKE_COMMAND} -E make_directory $<TARGET_FILE_DIR:render_wav>/out)

# Audible device test: opens the real audio device and plays a short tone.
add_executable(play_test tests/play_test.cpp)
target_link_libraries(play_test PRIVATE sg_audio_core_ffi)

# File player test: decode a generated WAV, retune it, render offline.
add_executable(file_player_test tests/file_player_test.cpp)
target_link_libraries(file_player_test PRIVATE sg_audio_core_ffi)
add_custom_command(TARGET file_player_test PRE_BUILD
    COMMAND ${CMAKE_COMMAND} -E make_directory $<TARGET_FILE_DIR:file_player_test>/out)

# 432 tuning proof: chord + tremolo through the real player, Goertzel-measured.
add_executable(tune_verify_test tests/tune_verify_test.cpp)
target_link_libraries(tune_verify_test PRIVATE sg_audio_core_ffi)
add_custom_command(TARGET tune_verify_test PRE_BUILD
    COMMAND ${CMAKE_COMMAND} -E make_directory $<TARGET_FILE_DIR:tune_verify_test>/out)

# Same proof on a REAL song (out/real_song.mp3); skips if none is present.
add_executable(real_music_tune_test tests/real_music_tune_test.cpp)
target_link_libraries(real_music_tune_test PRIVATE sg_audio_core_ffi)

# Diagnostic: what sample rates can this machine's audio hardware open?
add_executable(device_probe tests/device_probe.cpp)
target_include_directories(device_probe PRIVATE ${MINIAUDIO_DIR})

# Composer clips: one track's source placed at several points on the timeline.
add_executable(clip_test tests/clip_test.cpp)
target_link_libraries(clip_test PRIVATE sg_audio_core_ffi)

# Memory stress: rapid retunes must not stack decode workers into an OOM.
add_executable(mem_stress_test tests/mem_stress_test.cpp)
target_link_libraries(mem_stress_test PRIVATE sg_audio_core_ffi)
if(WIN32)
    target_link_libraries(mem_stress_test PRIVATE psapi)
endif()
add_custom_command(TARGET mem_stress_test PRE_BUILD
    COMMAND ${CMAKE_COMMAND} -E make_directory $<TARGET_FILE_DIR:mem_stress_test>/out)

# Drift test: render each soundscape offline (non-silent) + write demo WAVs.
add_executable(drift_test tests/drift_test.cpp)
target_link_libraries(drift_test PRIVATE sg_audio_core_ffi)
add_custom_command(TARGET drift_test PRE_BUILD
    COMMAND ${CMAKE_COMMAND} -E make_directory $<TARGET_FILE_DIR:drift_test>/out)

# Voice test: verify the playback chain (rumble cut, gate, voice EQ) offline.
add_executable(voice_test tests/voice_test.cpp)
target_link_libraries(voice_test PRIVATE sg_audio_core_ffi)
add_custom_command(TARGET voice_test PRE_BUILD
    COMMAND ${CMAKE_COMMAND} -E make_directory $<TARGET_FILE_DIR:voice_test>/out)

# Scene/composer test: layer mixing + offline render.
add_executable(hear_test tests/hear_test.cpp)
target_link_libraries(hear_test PRIVATE sg_audio_core_ffi)

add_executable(scene_test tests/scene_test.cpp)
target_link_libraries(scene_test PRIVATE sg_audio_core_ffi)
add_custom_command(TARGET scene_test PRE_BUILD
    COMMAND ${CMAKE_COMMAND} -E make_directory $<TARGET_FILE_DIR:scene_test>/out)

# Click hunter: renders engines in small blocks + mid-stream param changes,
# scans output for discontinuities (clicks/pops).
add_executable(click_test tests/click_test.cpp)
target_link_libraries(click_test PRIVATE sg_audio_core_ffi)
add_custom_command(TARGET click_test PRE_BUILD
    COMMAND ${CMAKE_COMMAND} -E make_directory $<TARGET_FILE_DIR:click_test>/out)

# 3D spatializer (full-sphere binaural placer) unit test.
add_executable(spatial3d_test tests/spatial3d_test.cpp)
target_link_libraries(spatial3d_test PRIVATE sg_audio_core)

# Crackle probe: measures the Sleep bed+Space scenario (diagnostic).
add_executable(crackle_probe tests/crackle_probe.cpp)
target_link_libraries(crackle_probe PRIVATE sg_audio_core_ffi)
add_custom_command(TARGET crackle_probe PRE_BUILD
    COMMAND ${CMAKE_COMMAND} -E make_directory $<TARGET_FILE_DIR:crackle_probe>/out)
