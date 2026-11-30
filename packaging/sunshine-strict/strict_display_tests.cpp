#include "matchdesk_strict_display.h"

#include <cassert>

using namespace matchdesk_strict_display;

int main() {
  assert(!required("disabled"));
  assert(required("required"));
  assert(required(""));
  assert(required("requird"));
  assert(!valid_profile("requird", true, "ddx", "{01234567-89ab-cdef-0123-456789abcdef}", "approved-output"));
  assert(!valid_profile("required", false, "ddx", "{01234567-89ab-cdef-0123-456789abcdef}", "approved-output"));
  assert(!valid_profile("required", true, "", "{01234567-89ab-cdef-0123-456789abcdef}", "approved-output"));
  assert(!valid_profile("required", true, "ddx", "", "approved-output"));
  assert(!valid_profile("required", true, "ddx", "{01234567-89ab-cdef-0123-456789abcdef}", ""));

  constexpr auto id = "{01234567-89ab-cdef-0123-456789abcdef}";
  constexpr auto path = "\\\\?\\DISPLAY#VIRTUAL#1";
  assert(valid_profile("required", true, "ddx", id, path));
  assert(!valid_profile("required", true, "ddx", "{00000000-0000-0000-0000-000000000000}", path));

  assert(exclusive_output({true, 1, true, true, true, true}));
  assert(!exclusive_output({false, 1, true, true, true, true}));
  assert(!exclusive_output({true, 0, true, true, true, true}));
  assert(!exclusive_output({true, 2, true, true, true, true}));
  assert(!exclusive_output({true, 1, false, true, true, true}));
  assert(!exclusive_output({true, 1, true, false, true, true}));
  assert(!exclusive_output({true, 1, true, true, false, true}));
  assert(!exclusive_output({true, 1, true, true, true, false}));
  assert(!can_capture("required", {}, "\\\\.\\DISPLAY1"));
  assert(!can_capture("required", path, {}));
  assert(can_capture("disabled", {}, {}));
  assert(!topology_ok("required", {}));
}
