/* Force-included (MSVC /FI) before every shine source file so GCC's
   __attribute__((unused)) compiles cleanly under MSVC. */
#pragma once
#ifdef _MSC_VER
#define __attribute__(x)
#endif
