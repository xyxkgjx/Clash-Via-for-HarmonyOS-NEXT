# The library is loaded at runtime by ArkTS. Initial-exec TLS can fail at dlopen.
execute_process(COMMAND "${READELF}" -rW "${LIB}"
    RESULT_VARIABLE result OUTPUT_VARIABLE relocations ERROR_VARIABLE detail)
if(NOT "${result}" STREQUAL "0")
    message(FATAL_ERROR "Cannot inspect ${LIB} with ${READELF}: ${result} ${detail}")
endif()

if(ABI STREQUAL "arm64-v8a")
    set(forbidden "R_AARCH64_TLS_TPREL")
    set(required "R_AARCH64_TLSDESC")
elseif(ABI STREQUAL "x86_64")
    set(forbidden "R_X86_64_TPOFF")
    set(required "R_X86_64_DTPMOD64")
else()
    message(FATAL_ERROR "Unsupported ABI: ${ABI}")
endif()

string(FIND "${relocations}" "${forbidden}" bad)
string(FIND "${relocations}" "${required}" good)
if(NOT bad EQUAL -1 OR good EQUAL -1)
    message(FATAL_ERROR
        "${ABI}: expected ${required} and no ${forbidden} in ${LIB}. "
        "Rebuild with core/scripts/build-core-ohos.ps1 -Arch all, then rebuild entry.")
endif()
message(STATUS "Clash Via: native TLS verified for ${ABI} (${required})")
