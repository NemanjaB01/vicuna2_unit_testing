cmake_minimum_required(VERSION 3.20)

# CV32E40X core + CMO coprocessor, without Vicuna.
#
#   cmake -S build_model/cmo_e40x -B build_model/cmo_e40x/build
#   cmake --build build_model/cmo_e40x/build -j
#   ctest --test-dir build_model/cmo_e40x/build --output-on-failure

project(cmo_e40x LANGUAGES CXX)
include(CTest)
find_package(verilator REQUIRED HINTS ${CMAKE_CURRENT_SOURCE_DIR}/../../toolchain/verilator)

if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Release)
endif()

set(CORE_DIR ${CMAKE_CURRENT_SOURCE_DIR}/../../rtl/cv32e40x        CACHE PATH "CV32E40X repository")
set(CMO_DIR  ${CMAKE_CURRENT_SOURCE_DIR}/../../rtl/cmo_coprocessor CACHE PATH "CMO coprocessor repository")

# Core source files in the order given by its manifest
file(STRINGS ${CORE_DIR}/cv32e40x_manifest.flist MANIFEST REGEX "^\\$\\{DESIGN_RTL_DIR\\}/.*\\.sv")
set(CORE_SRCS "")
foreach(LINE ${MANIFEST})
    if(NOT LINE MATCHES "rvfi|bhv/cv32e40x_wrapper")
        string(REPLACE "\${DESIGN_RTL_DIR}" "${CORE_DIR}/rtl" LINE "${LINE}")
        string(STRIP "${LINE}" LINE)
        list(APPEND CORE_SRCS ${LINE})
    endif()
endforeach()

add_executable(cmo_e40x_test cmo_e40x_tb.cpp)
target_compile_features(cmo_e40x_test PRIVATE cxx_std_14)

verilate(cmo_e40x_test
    SOURCES
        ${CORE_SRCS}
        ${CMO_DIR}/rtl/cmo_core.sv
        ${CMO_DIR}/rtl/cmo_xif_wrapper.sv
        ${CMO_DIR}/tb/integration/cmo_integration_top.sv
        ${CMAKE_CURRENT_SOURCE_DIR}/cmo_e40x_top.sv

    INCLUDE_DIRS
        ${CORE_DIR}/rtl/include

    TOP_MODULE
        cmo_e40x_top

    PREFIX
        Vcmo_e40x_top

    VERILATOR_ARGS
        -Wno-fatal -Wno-lint -Wno-style -Wno-UNOPTFLAT -Wno-MULTIDRIVEN
)

add_test(NAME cmo_e40x COMMAND cmo_e40x_test)
