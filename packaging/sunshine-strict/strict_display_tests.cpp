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
  assert(valid_managed_profile("managed", true, true, "ddx", id, path));
  assert(advertises_privacy("required"));
  assert(advertises_privacy("managed"));
  assert(managed("extend"));
  assert(!advertises_privacy("extend"));
  assert(!required("extend"));
  assert(valid_managed_profile("extend", true, true, "ddx", id, path));
  assert(!valid_managed_profile("extend", false, true, "ddx", id, path));
  assert(!topology_ok("extend", path));  // No managed extension guard owns the output.
  assert(!can_capture("extend", path, "\\\\.\\DISPLAY1"));

  const physical_primary_outputs primary {{0, 1, 5}};
  assert(primary_outputs_retained(primary, primary));
  assert(!primary_outputs_retained(primary, {}));
  assert(!primary_outputs_retained({}, {}));
  assert(!primary_outputs_retained(primary, {{0, 1, 6}}));
  assert(coexisting_host_permitted(host_observation::absent, host_observation::absent));
  assert(!coexisting_host_permitted(host_observation::present, host_observation::absent));
  assert(!coexisting_host_permitted(host_observation::absent, host_observation::present));
  assert(!coexisting_host_permitted(host_observation::unknown, host_observation::absent));
  assert(!coexisting_host_permitted(host_observation::absent, host_observation::unknown));
  assert(!valid_managed_profile("managed", false, true, "ddx", id, path));
  assert(!valid_managed_profile("managed", true, false, "ddx", id, path));
  assert(!valid_managed_profile("required", true, true, "ddx", id, path));
  assert(!valid_managed_profile("managed", true, true, "ddx", "", path));
  assert(decode_monitor_path("5c5c3f5c444953504c4159235649525455414c2331") == path);
  assert(decode_monitor_path("5c5c3f5c444953504c4159235649525455414c233z").empty());
  assert(decode_monitor_path(path).empty());
  assert(decode_monitor_path("5c5c3f5c444953504c41592300").empty());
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
