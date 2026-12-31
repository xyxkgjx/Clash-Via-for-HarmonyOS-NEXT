cmake_minimum_required(VERSION 3.5.0)
project(clash_napi)

set(NATIVERENDER_ROOT_PATH ${CMAKE_CURRENT_SOURCE_DIR})
set(PREBUILT_ARCH_DIR ${NATIVERENDER_ROOT_PATH}/prebuilt/${OHOS_ARCH})

include_directories(
    ${NATIVERENDER_ROOT_PATH}
    ${PREBUILT_ARCH_DIR}
    ${NATIVERENDER_ROOT_PATH}/../../../../core/ohosbridge
)

add_library(clash_napi SHARED
    napi_init.cpp
    socket_protect.cpp
)

# A cached or standalone Ninja build may run without the Hvigor prepareViaCore task.
# Teach Ninja how to produce both files before compiling napi_init.cpp or linking.
if(CMAKE_HOST_WIN32)
    if(OHOS_ARCH STREQUAL "arm64-v8a")
        set(VIA_ARCH arm64)
    elseif(OHOS_ARCH STREQUAL "x86_64")
        set(VIA_ARCH x86_64)
    else()
        message(FATAL_ERROR "Unsupported OHOS architecture: ${OHOS_ARCH}")
    endif()

    get_filename_component(VIA_CORE "${CMAKE_CURRENT_SOURCE_DIR}/../../../../core" ABSOLUTE)
    set(VIA_SCRIPT "${VIA_CORE}/scripts/build-core-ohos.ps1")
    set(VIA_ARCHIVE "${PREBUILT_ARCH_DIR}/libclash.a")
    set(VIA_HEADER "${PREBUILT_ARCH_DIR}/libclash.h")
    set(VIA_ENV "--unset=PSModulePath")
    if(OHOS_SDK_NATIVE)
        get_filename_component(VIA_SDK "${OHOS_SDK_NATIVE}/../../.." ABSOLUTE)
        if(EXISTS "${VIA_SDK}/default/openharmony/native/llvm/bin/clang.exe")
            list(APPEND VIA_ENV "DEVECO_SDK_HOME=${VIA_SDK}")
        endif()
    endif()

    file(GLOB VIA_INPUTS "${VIA_CORE}/ohosbridge/*" "${VIA_CORE}/scripts/*" "${VIA_CORE}/patches/*")
    add_custom_command(
        OUTPUT "${VIA_ARCHIVE}" "${VIA_HEADER}"
        COMMAND "${CMAKE_COMMAND}" -E env ${VIA_ENV}
            powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass
            -File "${VIA_SCRIPT}" -Arch "${VIA_ARCH}" -Incremental
        DEPENDS ${VIA_INPUTS}
        COMMENT "[ViaCore] Preparing native core for ${OHOS_ARCH}"
        VERBATIM
    )
    add_custom_target(via_native_core DEPENDS "${VIA_ARCHIVE}" "${VIA_HEADER}")
    add_dependencies(clash_napi via_native_core)
endif()

target_link_libraries(clash_napi PUBLIC
    -Wl,--whole-archive
    ${PREBUILT_ARCH_DIR}/libclash.a
    -Wl,--no-whole-archive
    libace_napi.z.so
    libhilog_ndk.z.so
    libnet_connection.so
    m
    dl
    pthread
)

# Check the final shared object, after the linker has selected its TLS relocations.
set(TLS_CHECK "${CMAKE_CURRENT_SOURCE_DIR}/VerifyNativeTls.cmake")
set_property(TARGET clash_napi APPEND PROPERTY LINK_DEPENDS "${TLS_CHECK}")
add_custom_command(TARGET clash_napi POST_BUILD
    COMMAND "${CMAKE_COMMAND}" "-DREADELF=${CMAKE_READELF}"
            "-DLIB=$<TARGET_FILE:clash_napi>" "-DABI=${OHOS_ARCH}" -P "${TLS_CHECK}"
    VERBATIM
)
